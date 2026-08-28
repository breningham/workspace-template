#!/bin/bash
# One-screen overview of the workspace: branch, working-tree state, sync vs
# upstream, and whether each repo is indexed in the code graph. Also flags drift
# (configured-but-missing, and checked-out-but-unconfigured).
#
#   mise run status
set -uo pipefail

YAML_FILE="$(pwd)/repos.yaml"
[ -f "$YAML_FILE" ] || { echo "❌ repos.yaml not found. Run from the workspace root."; exit 1; }

# Load indexed paths once at startup to avoid one process per repo.
INDEXED_PATHS=$(codebase-memory-mcp cli list_projects '{}' 2>/dev/null \
    | python3 -c "import json,sys; d=json.load(sys.stdin); [print(p['root_path']) for p in d.get('projects',[])]" 2>/dev/null \
    || true)

graph_indexed() { # $1 = absolute repo path
    printf '%s\n' "$INDEXED_PATHS" | grep -qxF "$1"
}

sync_str() { # $1 = repo path → ↑ahead ↓behind, ✓ in sync, or — no upstream
    local lr behind ahead s=""
    lr=$(git -C "$1" rev-list --count --left-right '@{u}...HEAD' 2>/dev/null) || { printf '—'; return; }
    behind=${lr%%	*}; ahead=${lr##*	}
    [ "${ahead:-0}" -gt 0 ] && s="↑$ahead"
    [ "${behind:-0}" -gt 0 ] && s="${s:+$s }↓$behind"
    printf '%s' "${s:-✓}"
}

row() { printf '  %-34s %-22s %-7s %-8s %s\n' "$1" "$2" "$3" "$4" "$5"; }

render_checkout() {
    local label="$1" path="$2" indexed="$3" cur state g
    cur=$(git -C "$path" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "?")
    state=$([ -z "$(git -C "$path" status --porcelain 2>/dev/null)" ] && echo clean || echo "dirty")
    if [ "$indexed" -eq 1 ] && graph_indexed "$(cd "$path" && pwd -P)"; then
        g="✓"
    else
        g="—"
    fi
    row "$label" "$cur" "$state" "$(sync_str "$path")" "$g"
}

# Collect configured paths so we can diff against what's on disk.
CONFIGURED=$(mktemp)

printf '\n'
row "REPO" "BRANCH" "STATE" "SYNC" "GRAPH"
printf '  %s\n' "----------------------------------------------------------------------"

CATALOGUED=0
while read -r repo; do
    [ -z "$repo" ] && continue
    NAME=$(echo "$repo" | yq '.name')

    if [ "$(echo "$repo" | yq '.checkout')" = "false" ]; then
        CATALOGUED=$((CATALOGUED + 1))
        echo "$(pwd)/$NAME" >> "$CONFIGURED"
        continue
    fi

    echo "$(pwd)/$NAME" >> "$CONFIGURED"
    if [ -d "$NAME" ]; then
        PRIMARY=$(cd "$NAME" && pwd -P)
        render_checkout "$NAME" "$NAME" 1
        git -C "$NAME" worktree list --porcelain 2>/dev/null | while IFS= read -r line; do
            case "$line" in
                worktree\ *)
                    P=${line#worktree }
                    [ "$P" = "$PRIMARY" ] && continue
                    [ -d "$P" ] || continue
                    case "$P" in
                        "$(pwd)/"*) LABEL=${P#"$(pwd)/"};;
                        *) LABEL=$P;;
                    esac
                    render_checkout "$LABEL" "$P" 0
                    ;;
            esac
        done
    else
        row "$NAME" "—" "MISSING" "—" "—"
    fi
done < <(yq -o=j -I=0 '.repos[]' "$YAML_FILE")

# Drift: top-level git checkouts not described by repos.yaml.
UNTRACKED=""
for d in */; do
    d=${d%/}
    case "$d" in .scripts|.github) continue;; esac
    [ -d "$d/.git" ] || [ -f "$d/.git" ] || continue
    grep -qx "$(pwd)/$d" "$CONFIGURED" 2>/dev/null && continue
    UNTRACKED="${UNTRACKED}  ⚠️  $d (on disk, not in repos.yaml)\n"
done
rm -f "$CONFIGURED"

if [ -n "$UNTRACKED" ]; then
    printf '\nDrift:\n'
    printf '%b' "$UNTRACKED"
fi
[ "$CATALOGUED" -gt 0 ] && printf '\n  %s catalogued entries not checked out (checkout: false)\n' "$CATALOGUED"
printf '\n'
