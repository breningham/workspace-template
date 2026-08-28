#!/bin/bash
# Remove a repo from repos.yaml and delete its checkout.
#
#   mise run rm <name>
#   mise run rm <name> --yes          # no confirmation prompt
#   mise run rm <name> --keep-files   # drop the repos.yaml entry only
#   mise run rm <name> --force        # delete even with unpushed/uncommitted work
set -euo pipefail

source "$(dirname "$0")/_repo-safety.sh"

YAML_FILE="$(pwd)/repos.yaml"
[ -f "$YAML_FILE" ] || { echo "❌ repos.yaml not found. Run from the workspace root."; exit 1; }

NAME="" ; ASSUME_YES=0 ; KEEP_FILES=0 ; FORCE=0

# `mise run rm` passes usage-parsed values as usage_* env vars (not $@); seed
# from those, then let any positional args below override (direct invocation).
[ -n "${usage_name:-}" ]            && NAME="$usage_name"
[ "${usage_yes:-}" = "true" ]       && ASSUME_YES=1
[ "${usage_keep_files:-}" = "true" ] && KEEP_FILES=1
[ "${usage_force:-}" = "true" ]     && FORCE=1

while [ $# -gt 0 ]; do
    case "$1" in
        -y|--yes)     ASSUME_YES=1; shift;;
        --keep-files) KEEP_FILES=1; shift;;
        --force)      FORCE=1; shift;;
        -h|--help)    sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
        -*)           echo "❌ Unknown flag: $1"; exit 1;;
        *)            [ -z "$NAME" ] && NAME="$1" || { echo "❌ Unexpected arg: $1"; exit 1; }; shift;;
    esac
done

[ -n "$NAME" ] || { echo "❌ Usage: mise run rm <repo-name> [--yes] [--keep-files] [--force]"; exit 1; }

if ! NAME="$NAME" yq -e '.repos[] | select(.name == strenv(NAME)) | .name' "$YAML_FILE" >/dev/null 2>&1; then
    echo "❌ '$NAME' is not in repos.yaml."; exit 1
fi

if [ "$KEEP_FILES" -eq 0 ]; then
    if [ -d "$NAME" ]; then
        PRIMARY=$(cd "$NAME" && pwd -P)
        LINKED=""
        while IFS= read -r line; do
            case "$line" in
                worktree\ *)
                    P=${line#worktree }
                    [ "$P" = "$PRIMARY" ] || LINKED="${LINKED}  • $P\n"
                    ;;
            esac
        done < <(git -C "$NAME" worktree list --porcelain 2>/dev/null)
        if [ -n "$LINKED" ]; then
            printf "❌ Remove linked worktrees before removing '%s':\n%b" "$NAME" "$LINKED"
            echo "   Use 'mise run wt list $NAME' and 'mise run wt rm $NAME <branch>'."
            exit 1
        fi
    fi

    RISKS=()
    if [ -d "$NAME" ]; then
        while IFS= read -r risk; do
            [ -n "$risk" ] && RISKS+=("$risk")
        done < <(repo_risks "$NAME" all)
    fi

    require_safe "$NAME" "$FORCE" ${RISKS+"${RISKS[@]}"}
    require_confirmation "Remove '$NAME' and delete its files?" "$ASSUME_YES"
fi

# Drop it from the codebase-memory-mcp index (best-effort).
if command -v codebase-memory-mcp >/dev/null 2>&1; then
    REPO_PATH="$(pwd)/$NAME"
    PROJECT_NAME=$(printf '%s' "${REPO_PATH#/}" | tr '/' '-')
    codebase-memory-mcp cli delete_project "{\"project\": \"$PROJECT_NAME\"}" 2>/dev/null || true
fi

if [ "$KEEP_FILES" -eq 0 ]; then
    rm -rf "$NAME"
    echo "🗑️  Removed '$NAME'."
fi

NAME="$NAME" yq -i 'del(.repos[] | select(.name == strenv(NAME)))' "$YAML_FILE"
echo "✅ Removed '$NAME' from repos.yaml."
