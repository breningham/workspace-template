#!/bin/bash
# Put canonical checkouts back on the branch repos.yaml declares for them
# (`branch`, default main), then fast-forward it from origin.
#
#   mise run reset <repo>    One checkout
#   mise run reset --all     Every checkout
#
# Branches and commits are never deleted: the previous branch stays as it was.
# A checkout with uncommitted changes to tracked files is skipped, and a
# default branch that cannot fast-forward is left where it is. Failures do not
# stop the rest; the run ends with a summary and a non-zero exit status.
set -uo pipefail

YAML_FILE="$(pwd)/repos.yaml"
# mise passes the spec values as usage_*; fall back to $1 for direct invocation.
TARGET="${usage_repo:-${1:-}}"
ALL="${usage_all:-false}"
[ "$TARGET" = "--all" ] && { ALL=true; TARGET=""; }

if [ ! -f "$YAML_FILE" ]; then
    echo "❌ repos.yaml not found. Run this from the workspace root."
    exit 1
fi

if [ "$ALL" = "true" ] && [ -n "$TARGET" ]; then
    echo "❌ Pass a repo or --all, not both."
    exit 1
fi
if [ "$ALL" != "true" ] && [ -z "$TARGET" ]; then
    echo "❌ Usage: mise run reset <repo> | --all"
    exit 1
fi

if [ -n "$TARGET" ] && [ -z "$(yq ".repos[] | select(.name == \"$TARGET\") | .name" "$YAML_FILE")" ]; then
    echo "❌ '$TARGET' is not in repos.yaml."
    exit 1
fi

FAILURES=()
fail() { # $1 = label, $2 = reason
    echo "  ⚠️ $2 — $1"
    FAILURES+=("$1 — $2")
}

reset_repo() { # $1 = name, $2 = branch
    local name="$1" branch="$2" current
    if [ ! -d "$name" ]; then
        [ -n "$TARGET" ] && fail "$name" "not checked out"
        return
    fi

    current=$(git -C "$name" branch --show-current)
    echo "🔄 $name ($current → $branch)"

    if [ -n "$(git -C "$name" status --porcelain --untracked-files=no)" ]; then
        fail "$name" "uncommitted changes on $current"
        return
    fi

    git -C "$name" fetch --quiet origin || { fail "$name" "fetch failed"; return; }
    if [ "$current" != "$branch" ]; then
        git -C "$name" switch --quiet "$branch" || { fail "$name" "switch to $branch failed"; return; }
    fi
    git -C "$name" merge --ff-only --quiet "origin/$branch" 2>/dev/null ||
        fail "$name" "$branch cannot fast-forward to origin/$branch"
}

while IFS=$'\t' read -r name branch; do
    [ -z "$name" ] && continue
    [ -n "$TARGET" ] && [ "$name" != "$TARGET" ] && continue
    reset_repo "$name" "$branch"
done < <(yq -r '.repos[] | select(.checkout != false) | [.name, .branch // "main"] | @tsv' "$YAML_FILE")

if [ ${#FAILURES[@]} -gt 0 ]; then
    echo
    echo "❌ Reset finished with ${#FAILURES[@]} failure(s):"
    printf '   • %s\n' "${FAILURES[@]}"
    exit 1
fi

echo "✅ Reset complete."
