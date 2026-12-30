#!/bin/bash
# Inline the shared agent bodies (.agents/agents/*.md), skill bodies
# (.agents/skills/*.md) and reusable fragments (.agents/fragments/*.md) into the
# Claude and Copilot definitions (.claude/agents/*.md,
# .github/agents/*.agent.md, .claude/skills/*/SKILL.md,
# .claude/output-styles/*.md, .codex/*.config.toml).
#
# Claude Code does not expand @path imports inside agent files — the markdown
# body becomes the subagent's system prompt verbatim — so each
# .claude/agents/<name>.md keeps its own frontmatter and pulls its body from
# the shared file between include markers:
#
#   <!-- BEGIN include: .agents/agents/<name>.md -->
#   ...inlined by this script — edit the shared file, not this block...
#   <!-- END include -->
#
#   mise run agents           Re-inline every include after editing a shared body.
#   mise run agents --check    Report drift without writing (used by mise run check).
set -euo pipefail
shopt -s nullglob

CHECK=0
[ "${usage_check:-}" = "true" ] && CHECK=1
for arg in "$@"; do
    [ "$arg" = "--check" ] && CHECK=1
done

cd "$(dirname "$0")/.."

DRIFTED=0

for FILE in .claude/agents/*.md .github/agents/*.agent.md .claude/skills/*/SKILL.md .claude/output-styles/*.md .codex/*.config.toml; do
    grep -q '<!-- BEGIN include: ' "$FILE" || continue

    BEGINS=$(grep -c '<!-- BEGIN include: ' "$FILE")
    ENDS=$(grep -c '<!-- END include -->' "$FILE" || true)
    if [ "$BEGINS" != "$ENDS" ]; then
        echo "❌ $FILE: $BEGINS BEGIN marker(s) but $ENDS END marker(s)"
        exit 1
    fi

    for SRC in $(sed -n 's/.*<!-- BEGIN include: \(.*\) -->.*/\1/p' "$FILE"); do
        if [ ! -f "$SRC" ]; then
            echo "❌ $FILE: include source not found: $SRC"
            exit 1
        fi
    done

    TMP=$(mktemp)
    awk '
        /<!-- BEGIN include: .* -->/ {
            print
            print ""
            src = $0
            sub(/.*<!-- BEGIN include: /, "", src)
            sub(/ -->.*/, "", src)
            while ((getline line < src) > 0) print line
            close(src)
            skip = 1
            next
        }
        /<!-- END include -->/ { print ""; print; skip = 0; next }
        !skip { print }
    ' "$FILE" > "$TMP"

    if cmp -s "$TMP" "$FILE"; then
        rm "$TMP"
        [ "$CHECK" -eq 1 ] || echo "✨ $FILE up to date"
    elif [ "$CHECK" -eq 1 ]; then
        rm "$TMP"
        echo "❌ $FILE is stale — run: mise run agents"
        DRIFTED=1
    else
        cat "$TMP" > "$FILE"
        rm "$TMP"
        echo "✅ $FILE regenerated"
    fi
done

exit "$DRIFTED"
