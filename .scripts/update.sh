#!/bin/bash
# Pull latest for every canonical checkout declared in repos.yaml.
# Fast-forward only, so local work is never clobbered.
#
#   mise run update            Update everything
#   mise run update backend    Only repos tagged 'backend'
#
# A repo that cannot fast-forward does not stop the rest; the run ends with a
# summary and a non-zero exit status.
set -uo pipefail

YAML_FILE="$(pwd)/repos.yaml"
# mise passes the [tag] arg as usage_tag; fall back to $1 for direct invocation.
TARGET_TAG="${usage_tag:-${1:-}}"

if [ ! -f "$YAML_FILE" ]; then
    echo "❌ repos.yaml not found. Run this from the workspace root."
    exit 1
fi

FAILURES=()
fail() { # $1 = label, $2 = reason
    echo "  ⚠️ $2 — $1"
    FAILURES+=("$1 — $2")
}

while read -r repo; do
    [ -z "$repo" ] && continue
    NAME=$(echo "$repo" | yq '.name')
    TAGS=$(echo "$repo" | yq '.tags[]' 2>/dev/null)

    if [ -n "$TARGET_TAG" ] && ! echo "$TAGS" | grep -q "^$TARGET_TAG$"; then
        continue
    fi

    [ -d "$NAME" ] || continue
    echo "🔄 $NAME"
    git -C "$NAME" pull --ff-only --quiet || fail "$NAME" "pull failed (not fast-forward?)"
done < <(yq -o=j -I=0 '.repos[]' "$YAML_FILE")

echo "ℹ️  Refresh the code graph with: mise run graph build"

if [ ${#FAILURES[@]} -gt 0 ]; then
    echo
    echo "❌ Update finished with ${#FAILURES[@]} failure(s):"
    printf '   • %s\n' ${FAILURES+"${FAILURES[@]}"}
    exit 1
fi

echo "✅ Update complete."
