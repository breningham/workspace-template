#!/bin/bash
# Show what is using the disk: each checkout with its inline worktrees, and the
# tool caches outside the workspace.
#
#   mise run disk                 # report only
#   mise run disk --prune         # run the caches' own cleanup commands first
#   mise run disk --prune --yes   # no confirmation prompt
set -uo pipefail

source "$(dirname "$0")/_repo-safety.sh"

YAML_FILE="$(pwd)/repos.yaml"
[ -f "$YAML_FILE" ] || { echo "❌ repos.yaml not found. Run from the workspace root."; exit 1; }

PRUNE=0 ; ASSUME_YES=0
[ "${usage_prune:-}" = "true" ] && PRUNE=1
[ "${usage_yes:-}" = "true" ]   && ASSUME_YES=1
for arg in "$@"; do
    case "$arg" in
        --prune)  PRUNE=1;;
        -y|--yes) ASSUME_YES=1;;
    esac
done

CLEANERS=()
for cleaner in "uv cache prune" "pre-commit gc" "npm cache clean --force"; do
    command -v "${cleaner%% *}" >/dev/null 2>&1 && CLEANERS+=("$cleaner")
done
ONE_GB_IN_KB=1048576

if [ "$PRUNE" -eq 1 ] && [ "${#CLEANERS[@]}" -gt 0 ]; then
    printf 'Cache cleanup:\n'
    printf '  %s\n' "${CLEANERS[@]}"
    require_confirmation "Run these?" "$ASSUME_YES"
    for cleaner in "${CLEANERS[@]}"; do
        printf '\n▸ %s\n' "$cleaner"
        $cleaner || echo "  ⚠️  $cleaner failed"
    done
fi

printf '\nMeasuring; a large workspace takes a few minutes.\n'
printf '\n%s\n' "$(df -h . | awk 'NR == 2 { print $4 " free of " $2 }')"

printf '\nCheckouts of 1G or more\n'
while IFS= read -r repo; do
    [ -d "$repo" ] || continue
    linked=$(git -C "$repo" worktree list --porcelain 2>/dev/null | grep -c "^worktree $(cd "$repo" && pwd -P)/.worktrees/" || true)
    du -k -d 1 "$repo" 2>/dev/null | awk -F'\t' -v repo="$repo" -v linked="$linked" '
        $2 == repo "/.worktrees" { worktrees = $1 }
        $2 == repo { total = $1 }
        END { printf "%d\t%s\t%d\t%d\n", total, repo, worktrees, linked }'
done < <(yq '.repos[] | select(.checkout != false) | .name' "$YAML_FILE") \
    | sort -rn \
    | awk -F'\t' -v min="$ONE_GB_IN_KB" '
        $1 < min { next }
        { printf "  %6.1fG  %-36s", $1 / min, $2 }
        $4 > 0 { printf "  %.1fG in %d %s", $3 / min, $4, ($4 == 1 ? "worktree" : "worktrees") }
        { printf "\n" }'

printf '\nCaches of 1G or more\n'
du -sk "$HOME"/.cache/* "$HOME"/Library/Caches/* "$HOME"/.npm/* "$HOME"/.gradle 2>/dev/null \
    | sort -rn \
    | awk -F'\t' -v min="$ONE_GB_IN_KB" -v home="$HOME" '
        $1 < min { next }
        { printf "  %6.1fG  ~%s\n", $1 / min, substr($2, length(home) + 1) }'

printf '\nmise run wt sweep removes finished worktrees; mise run disk --prune empties the tool caches.\n\n'
