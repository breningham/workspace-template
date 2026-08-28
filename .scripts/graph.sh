#!/bin/bash
# Drive the codebase-memory-mcp index for the workspace.
#
#   mise run graph build    Index every checked-out repo in repos.yaml
#                           (idempotent/incremental — also backfills repos cloned
#                           before indexing was wired in).
#   mise run graph status   Show per-repo node/edge counts.
#   mise run graph refresh  Alias for build.
#
set -euo pipefail

YAML_FILE="$(pwd)/repos.yaml"
COMMAND="${1:-build}"

if [ ! -f "$YAML_FILE" ]; then
    echo "❌ repos.yaml not found. Run this from the workspace root."
    exit 1
fi

resolve_paths() {
    yq -o=j -I=0 '.repos[]' "$YAML_FILE" | while read -r repo; do
        NAME=$(echo "$repo" | yq '.name')
        P="$NAME"
        if [ -d "$P" ]; then
            printf '%s\t%s\n' "$NAME" "$(pwd)/$P"
        fi
    done
}

case "$COMMAND" in
    build|refresh)
        echo "📊 Indexing workspace into codebase-memory-mcp..."
        resolve_paths | while IFS=$'\t' read -r ALIAS REPO_PATH; do
            echo "  📦 $ALIAS"
            codebase-memory-mcp cli index_repository "{\"repo_path\": \"$REPO_PATH\"}" 2>/dev/null
        done
        echo "✅ Index build complete. Indexed projects:"
        codebase-memory-mcp cli list_projects '{}' 2>/dev/null \
            | python3 -c "
import json, sys
d = json.load(sys.stdin)
for p in d.get('projects', []):
    print(f'  {p[\"name\"]}  ({p[\"nodes\"]} nodes, {p[\"edges\"]} edges)')
"
        ;;
    status)
        echo "=== Indexed projects ==="
        codebase-memory-mcp cli list_projects '{}' 2>/dev/null \
            | python3 -c "
import json, sys
d = json.load(sys.stdin)
for p in d.get('projects', []):
    print(f'--- {p[\"name\"]} ---')
    print(f'Nodes: {p[\"nodes\"]}')
    print(f'Edges: {p[\"edges\"]}')
    print(f'Path:  {p[\"root_path\"]}')
"
        ;;
    *)
        echo "❌ Unknown command. Available: build, refresh, status"
        exit 1
        ;;
esac
