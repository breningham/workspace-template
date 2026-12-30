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

select_repos() {
    local repo
    REPOS=()
    if [ -n "$ARG_REPO" ]; then
        require_repo "$ARG_REPO"
        REPOS=("$ARG_REPO")
        return
    fi
    while IFS= read -r repo; do
        if [ -d "$repo" ]; then REPOS+=("$repo"); fi
    done < <(yq '.repos[] | select(.checkout != false) | .name' "$YAML_FILE")
}

linked_worktrees() {
    local repo="$1" root path="" branch line
    root="$(cd "$repo" && pwd -P)/.worktrees"
    while IFS= read -r line; do
        case "$line" in
            worktree\ *) path=${line#worktree }; continue;;
            branch\ refs/heads/*) branch=${line#branch refs/heads/};;
            detached) branch="";;
            *) continue;;
        esac
        case "$path" in
            "$root"/*)
                if [ -d "$path" ]; then
                    printf '%s\t%s\n' "$path" "$branch"
                fi
                ;;
        esac
    done < <(git -C "$repo" worktree list --porcelain)
}

drop_empty_parents() {
    local path="$1" root="$2" parent
    parent=$(dirname "$path")
    while [ "$parent" != "$root" ] && rmdir "$parent" 2>/dev/null; do
        parent=$(dirname "$parent")
    done
    rmdir "$root" 2>/dev/null || true
}

sweep_verdict() {
    local path="$1" branch="$2" prs open dirty want number state head
    case "$branch" in
        "") echo "detached HEAD"; return 1;;
        main|master|develop|staging) echo "long-lived branch"; return 1;;
    esac
    prs=$(awk -F'\t' -v branch="$branch" '$1 == branch' <<< "$3")
    [ -n "$prs" ] || { echo "no pull request"; return 1; }
    open=$(awk -F'\t' '$3 == "OPEN" { printf "#%s ", $2 }' <<< "$prs")
    [ -z "$open" ] || { echo "${open}open"; return 1; }
    dirty=$(git -C "$path" status --porcelain | wc -l | tr -d ' ')
    [ "$dirty" -eq 0 ] || { echo "uncommitted changes ($dirty files)"; return 1; }
    for want in MERGED CLOSED; do
        while IFS=$'\t' read -r _ number state head; do
            [ "$state" = "$want" ] || continue
            if git -C "$path" merge-base --is-ancestor HEAD "$head" 2>/dev/null; then
                echo "#$number $(echo "$state" | tr '[:upper:]' '[:lower:]')"
                return 0
            fi
        done <<< "$prs"
    done
    echo "HEAD is not in $(awk -F'\t' '{ printf "%s#%s", sep, $2; sep = " " }' <<< "$prs")"
    return 1
}

clone_node_modules() {
    local canonical="$1" target="$2" dir
    while IFS= read -r dir; do
        [ -d "$target/$(dirname "$dir")" ] || continue
        rm -rf "$target/$dir.clone"
        if cp -cR "$canonical/$dir" "$target/$dir.clone"; then
            rm -rf "${target:?}/${dir:?}"
            mv "$target/$dir.clone" "$target/$dir"
        else
            rm -rf "$target/$dir.clone"
            echo "⚠️  Could not clone $dir; setup will install it."
        fi
    done < <(cd "$canonical" && find . -path ./.worktrees -prune -o -name node_modules -type d -prune -print | sed 's|^\./||')
}

link_worktree_files() {
    local repo="$1" canonical="$2" target="$3" file
    while IFS= read -r file; do
        [ -e "$canonical/$file" ] && [ -d "$(dirname "$target/$file")" ] || continue
        [ -e "$target/$file" ] || [ -L "$target/$file" ] && continue
        ln -s "$canonical/$file" "$target/$file"
        echo "🔗 Linked $file"
    done < <(REPO="$repo" yq '.repos[] | select(.name == strenv(REPO)) | .worktree_links[]?' "$YAML_FILE")
}

warn_lockfile_drift() {
    git -C "$1" diff --quiet -- package-lock.json 2>/dev/null \
        || echo "⚠️  Setup changed package-lock.json in $1"
}

drop_code_index() {
    local name
    command -v codebase-memory-mcp >/dev/null 2>&1 || return 0
    name=$(codebase-memory-mcp cli list_projects --format json --limit 10000 </dev/null 2>/dev/null \
        | ROOT="$1" jq -r '.projects[] | select(.root_path == env.ROOT) | .name') || return 0
    [ -n "$name" ] || return 0
    codebase-memory-mcp cli delete_project --project "$name" >/dev/null 2>&1 \
        || echo "⚠️  Could not delete the codebase-memory-mcp index of $1"
}

free_kb() {
    df -k "$1" | awk 'NR == 2 { print $4 }'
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

        clone_node_modules "$REPO_PATH" "$WORKTREE_PATH"
        link_worktree_files "$ARG_REPO" "$REPO_PATH" "$WORKTREE_PATH"
        if ! "$(dirname "$0")/_run-commands.sh" "$ARG_REPO" "$WORKTREE_PATH" "$YAML_FILE"; then
            echo "❌ Worktree created at $WORKTREE_PATH, but setup failed."
            exit 1
        fi
        warn_lockfile_drift "$WORKTREE_PATH"
        echo "✅ Worktree ready: $WORKTREE_PATH"
        ;;
    dedupe)
        require_repo "$ARG_REPO"
        REPO_PATH="$(cd "$ARG_REPO" && pwd -P)"
        TARGETS=()
        while IFS=$'\t' read -r path branch; do
            [ -z "$ARG_BRANCH" ] || [ "$branch" = "$ARG_BRANCH" ] || continue
            name="${branch:-${path##*/.worktrees/}}"
            if [ ! -d "$path/node_modules" ]; then
                printf '  keep    %-44s %s\n' "$name" "no node_modules"
            elif [ -n "$(git -C "$path" status --porcelain -- package-lock.json '*package.json')" ]; then
                printf '  keep    %-44s %s\n' "$name" "uncommitted package changes"
            else
                printf '  dedupe  %s\n' "$name"
                TARGETS+=("$path")
            fi
        done < <(linked_worktrees "$ARG_REPO")
        [ "${#TARGETS[@]}" -gt 0 ] || { echo "✅ No worktrees to dedupe."; exit 0; }
        require_confirmation "Replace node_modules in ${#TARGETS[@]} worktrees with clones of $ARG_REPO's?" "$ASSUME_YES"

        FREE_BEFORE=$(free_kb "$REPO_PATH")
        LEFT=0
        for path in "${TARGETS[@]}"; do
            echo "🧬 ${path##*/.worktrees/}"
            clone_node_modules "$REPO_PATH" "$path"
            link_worktree_files "$ARG_REPO" "$REPO_PATH" "$path"
            if "$(dirname "$0")/_run-commands.sh" "$ARG_REPO" "$path" "$YAML_FILE"; then
                warn_lockfile_drift "$path"
            else
                echo "⚠️  Setup failed in $path"
                LEFT=$((LEFT + 1))
            fi
        done
        awk -v kb="$(( $(free_kb "$REPO_PATH") - FREE_BEFORE ))" 'BEGIN { printf "📉 Freed %.1f GB\n", kb / 1048576 }'
        [ "$LEFT" -eq 0 ] || { echo "❌ Setup failed in $LEFT worktrees."; exit 1; }
        echo "✅ Worktrees deduplicated."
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
        drop_code_index "$WORKTREE_PATH"
        if [ "$FORCE" -eq 1 ]; then
            git -C "$ARG_REPO" branch -D "$ARG_BRANCH" 2>/dev/null || true
        elif ! git -C "$ARG_REPO" branch -d "$ARG_BRANCH" 2>/dev/null; then
            echo "   Kept branch '$ARG_BRANCH' because it is not merged. Delete it with --force."
        fi

        drop_empty_parents "$WORKTREE_PATH" "$WORKTREE_ROOT"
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
        select_repos
        for repo in ${REPOS+"${REPOS[@]}"}; do
            git -C "$repo" worktree prune --verbose
        done
        echo "✅ Worktree metadata pruned. Unregistered directories were left untouched."
        ;;
    sweep)
        command -v gh >/dev/null 2>&1 || { echo "❌ sweep reads pull request state through the GitHub CLI (gh)."; exit 1; }
        select_repos
        FINISHED=()
        for repo in ${REPOS+"${REPOS[@]}"}; do
            WORKTREES=$(linked_worktrees "$repo")
            [ -n "$WORKTREES" ] || continue
            if ! PRS=$(cd "$repo" && gh pr list --state all --limit 1000 \
                --json headRefName,number,state,headRefOid \
                --jq '.[] | [.headRefName, .number, .state, .headRefOid] | @tsv'); then
                echo "⚠️  $repo: could not list pull requests; its worktrees were left alone."
                continue
            fi
            printf '\n%s\n' "$repo"
            while IFS=$'\t' read -r path branch; do
                if verdict=$(sweep_verdict "$path" "$branch" "$PRS"); then
                    printf '  remove  %-44s %s\n' "$branch" "$verdict"
                    FINISHED+=("$repo"$'\t'"$path"$'\t'"$branch")
                else
                    printf '  keep    %-44s %s\n' "${branch:-${path##*/.worktrees/}}" "$verdict"
                fi
            done <<< "$WORKTREES"
        done
        printf '\n'
        [ "${#FINISHED[@]}" -gt 0 ] || { echo "✅ No finished worktrees to remove."; exit 0; }
        require_confirmation "Remove ${#FINISHED[@]} finished worktrees and their local branches?" "$ASSUME_YES"

        LEFT=0
        for entry in "${FINISHED[@]}"; do
            IFS=$'\t' read -r repo path branch <<< "$entry"
            if git -C "$repo" worktree remove "$path"; then
                drop_code_index "$path"
                git -C "$repo" branch -D "$branch" >/dev/null || true
                drop_empty_parents "$path" "$(cd "$repo" && pwd -P)/.worktrees"
                echo "🗑️  $repo $branch"
            else
                echo "⚠️  $repo $branch was left in place."
                LEFT=$((LEFT + 1))
            fi
        done
        [ "$LEFT" -eq 0 ] || { echo "❌ $LEFT worktrees could not be removed."; exit 1; }
        echo "✅ Finished worktrees removed."
        ;;
    *)
        echo "❌ Unknown command. Available: add, rm, list, prune, sweep, dedupe"
        exit 1
        ;;
esac
