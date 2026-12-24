# Testes no Kubernetes

Resultados obtidos em 24/12/2026 no cluster k3d `guess-game`, com um server e
nenhum agent. As saídas abaixo foram resumidas para facilitar a reprodução e
não contêm logs da aplicação, pois o backend expõe a senha do banco ao iniciar.

## Instalações do zero no macOS

Com clones novos do commit publicado `6e3c66b`, as instalações com e sem Helm
passaram no smoke test. O teste via port-forward também passou, e o HPA foi de
2 a 6 réplicas com carga e voltou a 2 após a remoção. O frontend reiniciou durante
a inicialização nas duas instalações e se recuperou automaticamente.

Em outra instalação com Helm em um cluster novo, os dois pods do frontend
reiniciaram uma vez. O log anterior confirmou a falha de resolução do upstream
enquanto o CoreDNS ainda falhava na verificação de prontidão:

```console
$ kubectl -n guess-game logs deployment/frontend --previous --tail=8
nginx: [emerg] host not found in upstream "backend" in /etc/nginx/conf.d/default.conf:9
```

O initContainer `wait-for-backend-dns` usa a própria imagem do frontend e aguarda
`getent hosts backend` resolver o Service. A espera termina assim que o nome
resolve, independentemente da prontidão dos pods do backend.

Após a correção, os arquivos locais foram validados em dois clusters novos no
macOS arm64. Os rollouts do PostgreSQL, backend e frontend concluíram nos dois:

| Instalação | Pods prontos | Reinícios dos containers e initContainers | `./scripts/smoke-test.sh` |
|---|---:|---:|---|
| Com Helm | 5/5 | 0 | 7/7 verificações passaram |
| Sem Helm | 5/5 | 0 | 7/7 verificações passaram |

Antes e depois da correção, os eventos de ambas as instalações registraram
`Successfully pulled image` para `pl4gu3/guess-game-frontend:1.0.0`,
`pl4gu3/guess-game-backend:1.0.0` e `postgres:16-alpine`, baixadas do Docker Hub
sem importação local. A consulta foi
`kubectl -n guess-game get events --field-selector reason=Pulled`.

## Smoke test inicial

```console
$ ./scripts/smoke-test.sh
PASS /api/health retornou 200
PASS GET / retornou 200
PASS GET /maker retornou 200
PASS GET /breaker retornou 200
PASS partida criada (OWp9bIPO)
PASS palpite errado rejeitado
PASS palpite certo retornou Correct
```

## Métricas e HPA

O metrics-server já entregava valores antes da carga, sem `<unknown>`:

```console
$ kubectl -n guess-game top pods
backend-6796468965-kstg8   17m   39Mi
backend-6796468965-x6vwb   14m   50Mi

$ kubectl -n guess-game get hpa backend
NAME      REFERENCE            TARGETS        MINPODS   MAXPODS   REPLICAS
backend   Deployment/backend   cpu: 15%/70%   2         6         2
```

A primeira versão da carga, com um laço serial por pod e limite de `100m`,
ficou entre 12% e 16% de CPU e não escalou. A latência limitava a quantidade de
requisições. O manifesto foi ajustado para dez laços concorrentes em cada um dos
três pods e limite de `250m`, mantendo requests pequenos.

```console
$ kubectl apply -f k8s/tests/load-generator.yaml
$ kubectl -n guess-game rollout status deployment/load-generator --timeout=90s
deployment "load-generator" successfully rolled out

# Coleta de HPA e Deployment a cada 15 segundos
02:16:29  CPU=13%   DESIRED=2  CURRENT=2  READY=2
02:16:44  CPU=73%   DESIRED=2  CURRENT=2  READY=2
02:16:59  CPU=400%  DESIRED=6  CURRENT=2  READY=2
02:17:14  CPU=168%  DESIRED=6  CURRENT=6  READY=6
```

Nenhum backend foi reiniciado durante a carga:

```console
$ kubectl -n guess-game get pods -l app.kubernetes.io/name=backend \
    -o 'custom-columns=NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount'
NAME                       RESTARTS
backend-6796468965-g7vw2   0
backend-6796468965-jwr2l   0
backend-6796468965-kstg8   0
backend-6796468965-kvc26   0
backend-6796468965-nhckp   0
backend-6796468965-x6vwb   0
```

Depois de `kubectl delete -f k8s/tests/load-generator.yaml`, o HPA voltou ao
mínimo em aproximadamente 106 segundos:

```text
02:18:42  CPU=44%  DESIRED=6  CURRENT=6  READY=6
02:20:13  CPU=14%  DESIRED=6  CURRENT=6  READY=6
02:20:28  CPU=16%  DESIRED=2  CURRENT=6  READY=2
```

## Falha de um pod do backend

Foram feitas 1.200 chamadas contínuas a `/api/health` enquanto um pod era
apagado. O Deployment ficou pronto novamente em 29 segundos.

```console
$ kubectl -n guess-game delete pod backend-6796468965-kstg8 --wait=false
pod "backend-6796468965-kstg8" deleted

ANTES:   backend-6796468965-kstg8, backend-6796468965-x6vwb
DEPOIS:  backend-6796468965-sqjtx, backend-6796468965-x6vwb
REQUISIÇÕES: 1200
FALHAS: 0
CÓDIGOS: 1200 HTTP 200
```

## Persistência e recuperação do banco

Foi criada a partida `YFgIuX0Q` e, em seguida, `postgres-0` foi apagado. O PVC
antes e depois manteve UID `974c26f6-5606-49c3-a9ab-d563db800859` e volume
`pvc-974c26f6-5606-49c3-a9ab-d563db800859`, sempre `Bound`.

```console
$ kubectl -n guess-game delete pod postgres-0 --wait=false
pod "postgres-0" deleted
$ kubectl -n guess-game wait --for=condition=Ready pod/postgres-0 --timeout=120s
pod/postgres-0 condition met
```

O backend não foi reiniciado manualmente. O acompanhamento da mesma partida
mostrou a conexão inválida, a atuação da liveness e a recuperação automática:

```text
tempo 0s:  reinícios 0/0, HTTP 500
tempo 31s: reinícios 0/0, HTTP 500
tempo 36s: reinícios 1/1, HTTP 502 durante a troca
tempo 41s: reinícios 1/1, HTTP 200, {"result":"Correct"}
```

A validação posterior da mesma partida também retornou `Correct`. Os dois
containers registraram último término como `Completed`, provocado pela probe
exec após três falhas consecutivas.

## Atualização e rollback

A tag local `pl4gu3/guess-game-backend:dev-update` foi criada a partir da mesma
imagem `dev` (digest local `sha256:aa367924...`) e importada no k3d. Somente a
tag do backend foi alterada no upgrade:

```console
$ helm upgrade guess-game k8s/guess-game -n guess-game --reuse-values \
    --set images.backend.tag=dev-update --wait --timeout=3m
REVISION: 2
STATUS: deployed

$ kubectl -n guess-game get deployment backend
IMAGE                                  DESIRED   READY
pl4gu3/guess-game-backend:dev-update   2         2
$ kubectl -n guess-game get hpa backend
TARGETS   DESIRED   CURRENT
14        2         2
```

O ReplicaSet de `dev-update` chegou a 2 réplicas e o de `dev` foi a zero. O
upgrade não sobrescreveu a quantidade controlada pelo HPA.

```console
$ helm rollback guess-game 1 -n guess-game --wait --timeout=3m
Rollback was a success!

$ kubectl -n guess-game get deployment backend
IMAGE                           DESIRED   READY
pl4gu3/guess-game-backend:dev   2         2
$ kubectl -n guess-game get hpa backend
TARGETS   DESIRED   CURRENT
27        2         2
```

O histórico terminou com revisão 2 `superseded` e revisão 3 `deployed`, com a
descrição `Rollback to 1`.

## Cypress já executado

Na validação anterior, os testes Cypress originais foram executados contra
`http://localhost:30300` com Cypress 13.16.0 no macOS arm64, em uma cópia
temporária que não alterou os testes do repositório:

```text
Full Program: 1.336 ms — aprovado
Same URL Post: 454 ms — aprovado
```

Em terminais abertos por editores, pode ser necessário executar o comando com
`env -u ELECTRON_RUN_AS_NODE` para que o Electron inicie normalmente.
