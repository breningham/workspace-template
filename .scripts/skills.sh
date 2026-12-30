#!/bin/bash
set -euo pipefail

LOCK="$(pwd)/skills-lock.json"
AGENT_DIR="$(pwd)/.agents/skills"
CLAUDE_DIR="$(pwd)/.claude/skills"
FORCE="${usage_force:-${1:-}}"

if [ ! -f "$LOCK" ]; then
    echo "❌ skills-lock.json not found."
    exit 1
fi

NAMES=$(yq -p json -o=t '.skills | keys | .[]' "$LOCK")

MISSING=""
for name in $NAMES; do
    if [ ! -f "$AGENT_DIR/$name/SKILL.md" ]; then
        MISSING="$MISSING $name"
    fi
done

if [ -n "$MISSING" ] || [ "$FORCE" == "--force" ] || [ "$FORCE" == "true" ]; then
    [ -n "$MISSING" ] && echo "📦 Restoring missing skills:$MISSING"
    skills experimental_install
fi

# experimental_install only writes .agents/skills; Claude Code reads .claude/skills.
mkdir -p "$CLAUDE_DIR"
LINKED=""
for name in $NAMES; do
    [ -f "$AGENT_DIR/$name/SKILL.md" ] || { echo "❌ Skill $name has no SKILL.md after restore."; exit 1; }
    [ -e "$CLAUDE_DIR/$name" ] && continue
    ln -sfn "../../.agents/skills/$name" "$CLAUDE_DIR/$name"
    LINKED="$LINKED $name"
done

[ -n "$LINKED" ] && echo "🔗 Linked into .claude/skills:$LINKED"
echo "✅ $(echo "$NAMES" | wc -w | tr -d ' ') locked skills present."
