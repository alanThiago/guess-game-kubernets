#!/usr/bin/env bash
set -euo pipefail

base_url=${BASE_URL:-http://localhost:30300}
base_url=${base_url%/}

pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*" >&2; exit 1; }

http_status() {
    curl -sS --max-time "$1" -o /dev/null -w '%{http_code}' "$base_url$2"
}

post() {
    curl -fsS --max-time 5 -H 'Content-Type: application/json' -d "$2" "$base_url$1"
}

json_string() {
    key=$1
    sed -n 's/.*"'"$key"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

command -v curl >/dev/null 2>&1 || fail 'curl e necessario'

deadline=$((SECONDS + 60))
status=
while (( SECONDS < deadline )); do
    remaining=$((deadline - SECONDS))
    if status=$(http_status "$((remaining < 2 ? remaining : 2))" /api/health 2>/dev/null) && [[ $status == 200 ]]; then
        break
    fi
    if (( SECONDS < deadline )); then sleep 1; fi
done
[[ $status == 200 ]] || fail '/api/health nao retornou 200 em 60s'
pass '/api/health retornou 200'

for path in / /maker /breaker; do
    status=$(http_status 5 "$path") && [[ $status == 200 ]] || fail "GET $path (HTTP ${status:-desconhecido})"
    pass "GET $path retornou 200"
done

game_id=$(post /api/create '{"password":"teste"}' | json_string game_id) || fail 'criacao da partida'
[[ $game_id =~ ^[[:alnum:]]{8}$ ]] || fail "game_id invalido: ${game_id:-vazio}"
pass "partida criada ($game_id)"

result=$(post "/api/guess/$game_id" '{"guess":"outro"}' | json_string result) || fail 'requisicao do palpite errado'
[[ -n $result && $result != Correct ]] || fail 'palpite errado foi aceito ou retornou resposta invalida'
pass 'palpite errado rejeitado'

result=$(post "/api/guess/$game_id" '{"guess":"teste"}' | json_string result) || fail 'requisicao do palpite certo'
[[ $result == Correct ]] || fail "palpite certo retornou: ${result:-vazio}"
pass 'palpite certo retornou Correct'
