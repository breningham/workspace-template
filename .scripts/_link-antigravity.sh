#!/bin/bash
# Links the workspace's Antigravity MCP config into the current checkout's
# .agents/mcp_config.json and hides it from git through the clone's local
# exclude file. Antigravity reads MCP servers from the opened folder's
# .agents/mcp_config.json, so child repos would otherwise get none of them.
# Run from a checkout by repos.yaml's global setup_commands.
set -euo pipefail

WORKSPACE_ROOT="$(cd "$1" && pwd)"
SOURCE="$WORKSPACE_ROOT/.agents/mcp_config.json"
TARGET=".agents/mcp_config.json"

if [ -e "$TARGET" ] && [ ! -L "$TARGET" ]; then
    echo "skipped: repo has its own $TARGET"
    exit 0
fi

if [ ! -f "$SOURCE" ] || [ -L "$SOURCE" ]; then
    python3 "$WORKSPACE_ROOT/.scripts/mcp.py" --only antigravity >/dev/null
fi

mkdir -p .agents
ln -sfn "$SOURCE" "$TARGET"

EXCLUDE_FILE=$(git rev-parse --path-format=absolute --git-path info/exclude)
mkdir -p "$(dirname "$EXCLUDE_FILE")"
grep -qxF "/$TARGET" "$EXCLUDE_FILE" 2>/dev/null || printf '\n/%s\n' "$TARGET" >> "$EXCLUDE_FILE"

echo "linked"
