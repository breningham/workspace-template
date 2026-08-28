#!/bin/bash
set -euo pipefail

source "$(dirname "$0")/_repo-safety.sh"

YAML_FILE="$(pwd)/repos.yaml"
COMMAND="${usage_command:-${1:-}}"
ARG_REPO="${usage_repo:-${2:-}}"
ARG_BRANCH="${usage_branch:-${3:-}}"
ARG_START_POINT="${usage_start_point:-${4:-HEAD}}"
ASSUME_YES=0
FORCE=0
[ "${usage_yes:-}" = "true" ] && ASSUME_YES=1
[ "${usage_force:-}" = "true" ] && FORCE=1
for arg in "$@"; do
    case "$arg" in
        -y|--yes) ASSUME_YES=1;;
        --force) FORCE=1;;
    esac
done

[ -f "$YAML_FILE" ] || { echo "❌ repos.yaml not found. Run from the workspace root."; exit 1; }

require_repo() {
    local repo="$1"
    [ -n "$repo" ] || { echo "❌ Repository name required."; exit 1; }
    REPO="$repo" yq -e '.repos[] | select(.name == strenv(REPO) and .checkout != false) | .name' "$YAML_FILE" >/dev/null 2>&1 \
        || { echo "❌ Repository '$repo' is not in the checked-out working set."; exit 1; }
    [ -d "$repo" ] && git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || { echo "❌ Repository '$repo' is not checked out. Run 'mise run setup'."; exit 1; }
}

exclude_inline_root() {
    local repo="$1" exclude_file
    exclude_file=$(git -C "$repo" rev-parse --path-format=absolute --git-path info/exclude)
    grep -qxF '.worktrees/' "$exclude_file" 2>/dev/null || printf '\n.worktrees/\n' >> "$exclude_file"
}

find_branch_worktree() {
    local repo="$1" branch="$2" path="" line
    while IFS= read -r line; do
        case "$line" in
            worktree\ *) path=${line#worktree };;
            branch\ refs/heads/*)
                [ "${line#branch refs/heads/}" = "$branch" ] && { printf '%s\n' "$path"; return 0; }
                ;;
        esac
    done < <(git -C "$repo" worktree list --porcelain)
    return 1
}

show_worktrees() {
    local repo="$1" count
    [ -d "$repo" ] || return 0
    git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
    count=$(git -C "$repo" worktree list --porcelain | grep -c '^worktree ' || true)
    [ "$count" -gt 1 ] || [ -n "$ARG_REPO" ] || return 0
    printf '\n%s\n' "$repo"
    git -C "$repo" worktree list
}

case "$COMMAND" in
    add)
        require_repo "$ARG_REPO"
        [ -n "$ARG_BRANCH" ] || { echo "❌ Usage: mise run wt add <repo> <branch> [start-point]"; exit 1; }
        git check-ref-format --branch "$ARG_BRANCH" >/dev/null

        REPO_PATH="$(cd "$ARG_REPO" && pwd -P)"
        WORKTREE_PATH="$REPO_PATH/.worktrees/$ARG_BRANCH"
        [ ! -e "$WORKTREE_PATH" ] || { echo "❌ Path already exists: $WORKTREE_PATH"; exit 1; }
        exclude_inline_root "$ARG_REPO"

        echo "🔍 Fetching latest remote state for '$ARG_REPO'..."
        git -C "$ARG_REPO" fetch origin --prune

        if git -C "$ARG_REPO" show-ref --quiet --verify "refs/heads/$ARG_BRANCH"; then
            echo "✨ Adding existing local branch '$ARG_BRANCH'..."
            git -C "$ARG_REPO" worktree add "$WORKTREE_PATH" "$ARG_BRANCH"
        elif git -C "$ARG_REPO" show-ref --quiet --verify "refs/remotes/origin/$ARG_BRANCH"; then
            echo "☁️ Adding remote branch '$ARG_BRANCH'..."
            git -C "$ARG_REPO" worktree add --track -b "$ARG_BRANCH" "$WORKTREE_PATH" "origin/$ARG_BRANCH"
        else
            git -C "$ARG_REPO" rev-parse --verify "$ARG_START_POINT^{commit}" >/dev/null
            echo "🌱 Creating '$ARG_BRANCH' from '$ARG_START_POINT'..."
            git -C "$ARG_REPO" worktree add -b "$ARG_BRANCH" "$WORKTREE_PATH" "$ARG_START_POINT"
        fi

        if ! "$(dirname "$0")/_run-commands.sh" "$ARG_REPO" "$WORKTREE_PATH" "$YAML_FILE"; then
            echo "❌ Worktree created at $WORKTREE_PATH, but setup failed."
            exit 1
        fi
        echo "✅ Worktree ready: $WORKTREE_PATH"
        ;;
    rm)
        require_repo "$ARG_REPO"
        [ -n "$ARG_BRANCH" ] || { echo "❌ Usage: mise run wt rm <repo> <branch>"; exit 1; }
        WORKTREE_PATH=$(find_branch_worktree "$ARG_REPO" "$ARG_BRANCH" || true)
        [ -n "$WORKTREE_PATH" ] || { echo "❌ No worktree has branch '$ARG_BRANCH'."; exit 1; }
        REPO_PATH="$(cd "$ARG_REPO" && pwd -P)"
        WORKTREE_ROOT="$REPO_PATH/.worktrees"
        case "$WORKTREE_PATH" in
            "$WORKTREE_ROOT"/*) ;;
            *) echo "❌ Refusing to remove a worktree outside $WORKTREE_ROOT"; exit 1;;
        esac

        RISKS=()
        while IFS= read -r risk; do
            [ -n "$risk" ] && RISKS+=("$risk")
        done < <(worktree_risks "$WORKTREE_PATH")
        require_safe "$WORKTREE_PATH" "$FORCE" ${RISKS+"${RISKS[@]}"}
        require_confirmation "Remove worktree '$ARG_BRANCH' and its local branch?" "$ASSUME_YES"

        [ "$FORCE" -eq 1 ] && WT_FORCE=(--force) || WT_FORCE=()
        git -C "$ARG_REPO" worktree remove "$WORKTREE_PATH" ${WT_FORCE+"${WT_FORCE[@]}"}
        if [ "$FORCE" -eq 1 ]; then
            git -C "$ARG_REPO" branch -D "$ARG_BRANCH" 2>/dev/null || true
        elif ! git -C "$ARG_REPO" branch -d "$ARG_BRANCH" 2>/dev/null; then
            echo "   Kept branch '$ARG_BRANCH' because it is not merged. Delete it with --force."
        fi

        parent=$(dirname "$WORKTREE_PATH")
        while [ "$parent" != "$WORKTREE_ROOT" ] && rmdir "$parent" 2>/dev/null; do
            parent=$(dirname "$parent")
        done
        rmdir "$WORKTREE_ROOT" 2>/dev/null || true
        echo "✅ Worktree removed."
        ;;
    list)
        if [ -n "$ARG_REPO" ]; then
            require_repo "$ARG_REPO"
            show_worktrees "$ARG_REPO"
        else
            while IFS= read -r repo; do
                [ -n "$repo" ] && show_worktrees "$repo"
            done < <(yq '.repos[] | select(.checkout != false) | .name' "$YAML_FILE")
        fi
        ;;
    prune)
        if [ -n "$ARG_REPO" ]; then
            require_repo "$ARG_REPO"
            REPOS=("$ARG_REPO")
        else
            REPOS=()
            while IFS= read -r repo; do
                [ -d "$repo" ] && REPOS+=("$repo")
            done < <(yq '.repos[] | select(.checkout != false) | .name' "$YAML_FILE")
        fi
        for repo in "${REPOS[@]}"; do
            git -C "$repo" worktree prune --verbose
        done
        echo "✅ Worktree metadata pruned. Unregistered directories were left untouched."
        ;;
    *)
        echo "❌ Unknown command. Available: add, rm, list, prune"
        exit 1
        ;;
esac
