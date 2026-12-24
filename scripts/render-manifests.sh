#!/usr/bin/env bash
set -euo pipefail

root_dir=$(cd "$(dirname "$0")/.." && pwd)
output="$root_dir/k8s/manifests/guess-game.yaml"
temporary=$(mktemp "${TMPDIR:-/tmp}/guess-game-manifests.XXXXXX")
trap 'rm -f "$temporary"' EXIT

cat > "$temporary" <<'EOF'
# ARQUIVO GERADO: não edite manualmente.
# Execute scripts/render-manifests.sh para regenerá-lo a partir do Helm Chart.
EOF

helm template guess-game "$root_dir/k8s/guess-game" -n guess-game >> "$temporary"
mv "$temporary" "$output"
trap - EXIT

printf 'Manifesto gerado em %s\n' "$output"
