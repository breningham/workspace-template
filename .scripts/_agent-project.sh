#!/bin/bash

find_agent_worktree() {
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

resolve_agent_project() {
    local workspace_root="$1" project="$2" worktree_branch="" start_point="" parse_options=1
    shift 2

    AGENT_ARGS=()
    while [ "$#" -gt 0 ]; do
        if [ "$parse_options" -eq 1 ]; then
            case "$1" in
                --worktree)
                    [ "$#" -ge 2 ] || { echo "Missing branch after --worktree"; return 1; }
                    worktree_branch="$2"
                    shift 2
                    continue
                    ;;
                --start-point)
                    [ "$#" -ge 2 ] || { echo "Missing ref after --start-point"; return 1; }
                    start_point="$2"
                    shift 2
                    continue
                    ;;
                --)
                    parse_options=0
                    shift
                    continue
                    ;;
            esac
        fi
        AGENT_ARGS+=("$1")
        shift
    done

    AGENT_PROJECT_DIR="$workspace_root/$project"
    [ -d "$AGENT_PROJECT_DIR" ] || { echo "Project directory not found: $AGENT_PROJECT_DIR"; return 1; }

    if [ -z "$worktree_branch" ]; then
        [ -z "$start_point" ] || { echo "--start-point requires --worktree"; return 1; }
        return 0
    fi

    git -C "$AGENT_PROJECT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || { echo "Project is not a Git checkout: $AGENT_PROJECT_DIR"; return 1; }

    local worktree_path
    worktree_path=$(find_agent_worktree "$AGENT_PROJECT_DIR" "$worktree_branch" || true)
    if [ -z "$worktree_path" ]; then
        local command=(mise run wt add "$project" "$worktree_branch")
        [ -n "$start_point" ] && command+=("$start_point")
        (cd "$workspace_root" && "${command[@]}") >&2
        worktree_path=$(find_agent_worktree "$AGENT_PROJECT_DIR" "$worktree_branch" || true)
    fi

    [ -n "$worktree_path" ] || { echo "Worktree was not created for branch: $worktree_branch"; return 1; }
    AGENT_PROJECT_DIR="$worktree_path"
}
