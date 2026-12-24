# Guess Game no Kubernetes

[![Teste no k3d (x86)](https://github.com/alanThiago/guess-game-kubernets/actions/workflows/k3d-x86.yml/badge.svg?branch=main)](https://github.com/alanThiago/guess-game-kubernets/actions/workflows/k3d-x86.yml)

Jogo de adivinhação com frontend React/NGINX, API Flask e PostgreSQL, implantado em um cluster Kubernetes local com k3d. Depois da instalação, acesse **http://localhost:30300**.

O README original da aplicação está em [docs/APP.md](docs/APP.md). Os testes já executados estão em [docs/TESTES.md](docs/TESTES.md).

## Arquitetura

```text
Navegador :30300
       |
       v
Service NodePort frontend
       |
       v
Deployment frontend (2 pods NGINX)
       |  /api (prefixo removido)
       v
Service ClusterIP backend
       |
       v
Deployment backend (2 a 6 pods Flask) <--- HPA / metrics-server
       |
       v
Service ClusterIP postgres
       |
       v
StatefulSet postgres (1 pod) ---> PVC / local-path-provisioner
```

## Pré-requisitos

```bash
docker version
k3d version
kubectl version --client
helm version
curl --version
```

Instale somente o que faltar. Helm é opcional e só é necessário para a instalação com Helm. Use Git para clonar o repositório e curl para o smoke test.

### Linux amd64 (Debian/Ubuntu)

A máquina do curso já fornece o k3d.

**curl** (o Git e os certificados também são usados no passo a passo):

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl git
```

**Docker Engine** ([instalador oficial](https://get.docker.com), para uso didático):

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker "$USER"
```

Depois de executar `usermod`, saia da sessão, entre novamente e confirme o acesso com `docker ps`. Se o Docker já estiver instalado, verifique se o serviço está ativo e se o usuário tem acesso.

**k3d** ([documentação oficial](https://k3d.io/stable/)):

```bash
curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
```

**kubectl** ([documentação oficial](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/)):

```bash
curl -fsSLo kubectl "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
rm kubectl
```

O kubectl deve estar a até uma versão minor do servidor Kubernetes. Se a versão estável estiver fora desse intervalo para o k3s indicado por `k3d version`, baixe uma versão compatível seguindo a documentação acima.

**Helm** ([documentação oficial](https://helm.sh/docs/intro/install/)):

```bash
curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4
chmod 700 get_helm.sh
./get_helm.sh
rm get_helm.sh
```

### macOS

Se o Docker estiver faltando, siga a [página oficial do Docker Desktop](https://docs.docker.com/desktop/setup/install/mac-install/) e abra o aplicativo antes de executar `docker ps`.

Use o [Homebrew](https://brew.sh/) para instalar as ferramentas que faltarem. Retire da lista o que já tiver e omita `helm` se for instalar sem Helm.

```bash
brew install k3d kubectl helm
```

## Instalação com Helm

Use esta opção **ou** a instalação sem Helm, nunca as duas no mesmo cluster.

Na primeira execução, o cluster baixa as imagens, o que pode demorar. Se o cluster estiver em uma VM e o navegador estiver fora dela, acesse `http://IP_DA_VM:30300` com o IP da VM, se a rede permitir. Outra opção é abrir `http://localhost:30300` no navegador dentro da VM. Isso vale para as duas formas de instalação.

```bash
git clone https://github.com/alanThiago/guess-game-kubernets.git
cd guess-game-kubernets
k3d cluster create guess-game -p "30300:30300@server:0"
kubectl config current-context
helm install guess-game k8s/guess-game -n guess-game --create-namespace --wait --timeout=10m
kubectl -n guess-game rollout status statefulset/postgres --timeout=10m
kubectl -n guess-game rollout status deployment/backend --timeout=10m
kubectl -n guess-game rollout status deployment/frontend --timeout=10m
kubectl -n guess-game get pods,svc,hpa,pvc
```

O contexto exibido deve ser `k3d-guess-game`. Nenhuma imagem precisa ser construída: o chart usa as imagens `pl4gu3/guess-game-backend:1.0.0`, `pl4gu3/guess-game-frontend:1.0.0` e `postgres:16-alpine`. Depois que todos os pods estiverem `Ready`, abra http://localhost:30300.

## Instalação sem Helm

Esta alternativa aplica o manifesto previamente gerado. Use-a **somente se não tiver usado Helm** neste cluster.

```bash
git clone https://github.com/alanThiago/guess-game-kubernets.git
cd guess-game-kubernets
k3d cluster create guess-game -p "30300:30300@server:0"
kubectl config current-context
kubectl create namespace guess-game
kubectl apply -n guess-game -f k8s/manifests/guess-game.yaml
kubectl -n guess-game rollout status statefulset/postgres --timeout=10m
kubectl -n guess-game rollout status deployment/backend --timeout=10m
kubectl -n guess-game rollout status deployment/frontend --timeout=10m
kubectl -n guess-game get pods,svc,hpa,pvc
```

O contexto deve ser `k3d-guess-game`. Depois que todos os pods estiverem `Ready`, abra http://localhost:30300. Para regenerar o manifesto após alterar o chart, instale Helm e execute `./scripts/render-manifests.sh`.

## Como jogar e validar

Em http://localhost:30300, abra **Maker**, informe uma senha e guarde o identificador gerado. Depois abra **Breaker**, informe esse identificador e tente descobrir a senha.

O smoke test requer `curl` e valida a página, a API e uma partida completa:

```bash
./scripts/smoke-test.sh
```

## Componentes instalados

| Recurso | Função | Motivo da escolha |
|---|---|---|
| Deployment `frontend` | Mantém 2 réplicas do NGINX que servem o React e encaminham `/api` | Componente sem estado, permite substituição e disponibilidade entre réplicas |
| Deployment `backend` | Mantém os pods Flask; a quantidade é controlada pelo HPA | API sem estado local, adequada a réplicas horizontais |
| StatefulSet `postgres` | Mantém 1 pod com identidade estável e volume próprio | Banco precisa de armazenamento persistente e identidade previsível |
| Services `frontend`, `backend` e `postgres` | Expõem o frontend por NodePort e dão nomes internos estáveis à API e ao banco | Desacoplam endereços dos pods; somente o frontend precisa ser acessível pelo host |
| HPA `backend` | Escala de 2 a 6 pods quando a média passa de 70% do CPU solicitado | Ajusta a API à carga sem escalar banco ou frontend desnecessariamente |
| ConfigMaps `frontend`, `backend` e `postgres-init` | Guardam configuração do NGINX, host/tipo do banco e SQL inicial | Separam configuração não sigilosa das imagens |
| Secret `postgres` | Guarda nome do banco, usuário e senha | Evita credenciais diretamente nos objetos de workload; os valores padrão são apenas demonstrativos |
| PVC `data-postgres-0` | Persiste os dados do PostgreSQL (1 GiB por padrão) | Mantém partidas após recriação do pod |
| initContainer `wait-for-postgres` | Aguarda o banco aceitar conexões antes de iniciar cada backend | O backend abre uma única conexão na inicialização |
| initContainer `wait-for-backend-dns` | Aguarda o DNS resolver o Service `backend` antes de iniciar o NGINX | Evita falha ao resolver o upstream durante a inicialização do cluster, sem esperar pela prontidão do backend |
| Probes | Verificam inicialização, prontidão e vida do NGINX, Flask e PostgreSQL | Evitam tráfego prematuro e recuperam containers que perderam a conexão útil |

O k3d/k3s já fornece componentes usados pelo projeto: o **metrics-server** entrega CPU ao HPA e o **local-path-provisioner** atende dinamicamente ao PVC usando a StorageClass padrão.

## Teste do HPA

Com a aplicação pronta, gere carga, acompanhe a escala e remova a carga:

```bash
kubectl apply -f k8s/tests/load-generator.yaml
kubectl -n guess-game rollout status deployment/load-generator --timeout=10m
kubectl -n guess-game get hpa backend --watch
```

Em outro terminal:

```bash
kubectl -n guess-game get deployment backend --watch
```

Quando o backend chegar ao número desejado de réplicas, encerre os `--watch` com `Ctrl+C` e remova a carga:

```bash
kubectl delete -f k8s/tests/load-generator.yaml
kubectl -n guess-game get hpa backend --watch
```

O resultado real do teste, incluindo a escala de 2 para 6 réplicas e o retorno a 2, está em [docs/TESTES.md](docs/TESTES.md#métricas-e-hpa).

## Decisões de design e equivalência com Docker Compose

| Docker Compose | Kubernetes |
|---|---|
| Três backends com IP fixo | Deployment `backend`, com réplicas controladas pelo HPA |
| Upstream do NGINX com os três IPs | NGINX encaminha `/api` ao Service `backend`, removendo o prefixo |
| Volume `pgdata` | PVC do StatefulSet `postgres` |
| `.env` | Valores do chart, distribuídos entre ConfigMaps e Secret conforme a configuração |
| `depends_on` com dependências saudáveis | initContainer aguarda o banco e probes de prontidão controlam o tráfego |
| `healthcheck` e política de `restart` | Probes verificam a saúde e a liveness aciona o reinício do container |
| Porta do NGINX publicada no host | Service NodePort `30300` com mapeamento no k3d |

- O Service `backend` distribui o tráfego entre os pods prontos. A lista de pods muda com o HPA, então o NGINX usa o nome estável do Service.
- A liveness faz um palpite real na partida reservada `healthcheck`. O Flask mantém uma única conexão e não reconecta ao banco. Como `/health` não detecta a perda dessa conexão, o palpite aciona o reinício quando ela deixa de funcionar.
- O [init.sql](k8s/guess-game/files/init.sql) cria a tabela e a partida reservada na inicialização do banco, evitando uma corrida entre as réplicas do backend.
- O HPA ajusta o backend de 2 a 6 pods conforme a carga, com alvo de 70% do request de CPU de `100m` por pod.
- O NodePort `30300` expõe o único ponto de entrada diretamente pelo k3d, dispensando Ingress.
- O código das aplicações foi preservado, por isso as limitações conhecidas continuam presentes.

## Configuração

Valores principais de [k8s/guess-game/values.yaml](k8s/guess-game/values.yaml):

| Valor | Padrão | Efeito |
|---|---:|---|
| `images.backend.repository` / `tag` | `pl4gu3/guess-game-backend` / `1.0.0` | Imagem da API |
| `images.frontend.repository` / `tag` | `pl4gu3/guess-game-frontend` / `1.0.0` | Imagem do frontend |
| `images.postgres.repository` / `tag` | `postgres` / `16-alpine` | Imagem do banco |
| `images.pullPolicy` | `IfNotPresent` | Reutiliza imagem presente no nó |
| `postgres.database` / `username` / `password` | `guessgame` / `guess` / `guess_secret` | Credenciais demonstrativas |
| `postgres.storage.size` | `1Gi` | Capacidade solicitada pelo PVC |
| `postgres.storage.storageClassName` | vazio | Usa a StorageClass padrão |
| `backend.replicas` | `2` | Aplicado somente com HPA desabilitado |
| `autoscaling.enabled` | `true` | Cria o HPA |
| `autoscaling.minReplicas` / `maxReplicas` | `2` / `6` | Limites do backend |
| `autoscaling.targetCPUUtilizationPercentage` | `70` | Alvo de CPU do HPA |
| `frontend.replicas` | `2` | Réplicas do NGINX |
| `frontend.nodePort` | `30300` | Porta exposta no nó |
| `*.resources.requests` / `limits` | veja o arquivo | Reservas e limites dos containers. O HPA usa somente os requests de CPU do backend como referência |

## Atualização e rollback

Com Helm, altere uma imagem por vez e espere o rollout. Use sempre uma tag imutável publicada, por exemplo uma versão posterior a `1.0.0`:

```bash
helm upgrade guess-game k8s/guess-game -n guess-game --reuse-values --set images.backend.tag=VERSAO --wait --timeout=5m
helm upgrade guess-game k8s/guess-game -n guess-game --reuse-values --set images.frontend.tag=VERSAO --wait --timeout=5m
helm upgrade guess-game k8s/guess-game -n guess-game --reuse-values --set images.postgres.tag=VERSAO --wait --timeout=5m
helm history guess-game -n guess-game
helm rollback guess-game REVISAO -n guess-game --wait --timeout=5m
```

Faça backup antes de atualizar o PostgreSQL. Upgrade de versão **major** exige um processo de migração dos dados, como dump/restore ou `pg_upgrade`; apenas trocar a tag não migra o volume. Alterar `postgres.password` no values muda o Secret, mas não a senha interna de um banco já inicializado no PVC.

Sem Helm, atualize os valores no chart, regenere `k8s/manifests/guess-game.yaml` com `./scripts/render-manifests.sh`, aplique-o e acompanhe os rollouts. `kubectl rollout undo deployment/backend -n guess-game` e o equivalente para `frontend` revertem Deployments; a atualização do StatefulSet/banco exige estratégia de backup e migração própria.

## Solução de problemas

- **Porta 30300 ocupada:** descubra e encerre o processo que usa a porta antes de criar o cluster (`sudo lsof -iTCP:30300 -sTCP:LISTEN` no Linux/macOS), ou escolha outra porta do host, mantendo o NodePort: `k3d cluster create guess-game -p "30301:30300@server:0"`; acesse `http://localhost:30301`.
- **Cluster criado sem o mapeamento:** use `kubectl port-forward -n guess-game service/frontend 8080:80` e acesse `http://localhost:8080`. Com o túnel aberto, rode `BASE_URL=http://localhost:8080 ./scripts/smoke-test.sh` em outro terminal, na raiz do repositório.
- **HPA mostra `<unknown>`:** aguarde o metrics-server e confirme `kubectl top pods -n guess-game` e `kubectl get apiservice v1beta1.metrics.k8s.io`. Pods novos podem levar algum tempo para produzir métricas.
- **Pods ainda baixando imagens:** acompanhe `kubectl get pods -n guess-game --watch` e inspecione eventos com `kubectl describe pod -n guess-game NOME_DO_POD`. Só acesse depois de `Ready`.
- **Contexto errado:** execute `kubectl config use-context k3d-guess-game` e confirme com `kubectl config current-context` antes de qualquer alteração.

## Remoção

Se instalou com Helm:

```bash
helm uninstall guess-game -n guess-game
kubectl get pvc -n guess-game
```

O PVC criado pelo StatefulSet permanece após `helm uninstall`, preservando os dados. Para remover todo o ambiente, inclusive os volumes internos do cluster:

```bash
k3d cluster delete guess-game
```

Na instalação sem Helm, pode-se ir diretamente à exclusão do cluster.

## Limitações conhecidas

- O backend mantém uma única conexão com o banco. Após reinício do PostgreSQL, `/health` ainda pode responder 200 e o jogo retornar 500 até a liveness reiniciar o backend.
- Um `game_id` inexistente usando PostgreSQL retorna HTTP 500, não 404.
- O backend imprime sua configuração, incluindo a senha do banco, ao iniciar. Não compartilhe esses logs; a aplicação precisaria ser alterada para eliminar essa exposição.
- As credenciais padrão são apenas para demonstração local.
- O PostgreSQL tem uma única réplica; o PVC preserva dados, mas não oferece alta disponibilidade nem backup.

## Estrutura do repositório

```text
.
├── Dockerfile                    # imagem do backend
├── frontend/Dockerfile           # build React e runtime NGINX
├── k8s/guess-game/               # Helm Chart e valores
├── k8s/manifests/guess-game.yaml # alternativa gerada sem Helm
├── k8s/tests/                    # gerador de carga do HPA
├── scripts/render-manifests.sh   # regenera o YAML alternativo
├── scripts/smoke-test.sh         # validação funcional
└── docs/                         # README original e evidências de testes
```

## Para o mantenedor: publicar imagens

Esta seção **não é necessária para executar o projeto**. Ela serve apenas ao mantenedor que publicará uma nova versão no Docker Hub. Autentique-se, crie o builder uma vez e publique para amd64 e arm64:

```bash
docker login
docker buildx create --name guess-game-builder --use
docker buildx inspect --bootstrap
docker buildx build --platform linux/amd64,linux/arm64 -t pl4gu3/guess-game-backend:VERSAO --push .
docker buildx build --platform linux/amd64,linux/arm64 -t pl4gu3/guess-game-frontend:VERSAO --push -f frontend/Dockerfile .
```

Depois, atualize as duas tags em `k8s/guess-game/values.yaml`, regenere o manifesto e valide os dois métodos de instalação antes de publicar a versão do repositório.
