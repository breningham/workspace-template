#!/bin/bash
# Bootstrap every repository declared in repos.yaml.
#
#   mise run setup              Bootstrap everything
#   mise run setup -- backend   Only repos tagged 'backend'
#
# One repo failing does not stop the rest; the run ends with a summary and a
# non-zero exit status so "complete" always means complete.
set -uo pipefail

YAML_FILE="$(pwd)/repos.yaml"
# mise passes the [tag] arg as usage_tag; fall back to $1 for direct invocation.
TARGET_TAG="${usage_tag:-${1:-}}"

if [ ! -f "$YAML_FILE" ]; then
    echo "❌ repos.yaml not found."
    exit 1
fi

FAILURES=()
CATALOGUED=0
fail() { # $1 = label, $2 = reason
    echo "   ❌ $2"
    FAILURES+=("$1 — $2")
}

echo "Bootstrapping workspace..."

while read -r repo; do
    [ -z "$repo" ] && continue
    NAME=$(echo "$repo" | yq '.name')
    URL=$(echo "$repo" | yq '.url')
    TAGS=$(echo "$repo" | yq '.tags[]')

    if [ -n "$TARGET_TAG" ] && ! grep -q "^$TARGET_TAG$" <<< "$TAGS"; then
        continue
    fi

    # checkout: false marks an entry as catalogued only — described here for
    # discovery, never cloned. Flip it to true (or drop it) to check the repo out.
    if [ "$(echo "$repo" | yq '.checkout')" = "false" ]; then
        CATALOGUED=$((CATALOGUED + 1))
        continue
    fi

    echo "📦 Processing $NAME..."

    BRANCH=$(echo "$repo" | yq '.branch // "main"')
    if [ ! -d "$NAME" ]; then
        if ! git clone -b "$BRANCH" "$URL" "$NAME"; then
            fail "$NAME" "clone failed"
            continue
        fi
        ./.scripts/_run-commands.sh "$NAME" "$NAME" "$YAML_FILE" \
            || fail "$NAME" "setup commands failed"
    else
        echo "   ✅ $NAME already exists."
        ./.scripts/_run-global-setup-commands.sh "$NAME" "$NAME" "$YAML_FILE" \
            || fail "$NAME" "global setup commands failed"
        while read -r worktree; do
            echo "   🌿 ${worktree#"$PWD/"}"
            ./.scripts/_run-global-setup-commands.sh "$NAME" "$worktree" "$YAML_FILE" \
                || fail "${worktree#"$PWD/"}" "global setup commands failed"
        done < <(git -C "$NAME" worktree list --porcelain | sed -n "s|^worktree \($PWD/$NAME/\.worktrees/.*\)|\1|p")
    fi
done < <(yq -o=j -I=0 '.repos[]' "$YAML_FILE")

[ "$CATALOGUED" -gt 0 ] && echo "📚 Skipped $CATALOGUED catalogued-only entries (checkout: false)."

if [ ${#FAILURES[@]} -gt 0 ]; then
    echo
    echo "❌ Workspace bootstrap finished with ${#FAILURES[@]} failure(s):"
    printf '   • %s\n' ${FAILURES+"${FAILURES[@]}"}
    exit 1
fi

echo "✅ Workspace bootstrap complete."
