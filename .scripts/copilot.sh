#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(dirname "$SCRIPT_DIR")"
PROJECT="${1:-}"
MCP_CONFIG="$WORKSPACE_ROOT/.mcp.json"

source "$SCRIPT_DIR/_agent-project.sh"

if [ -z "$PROJECT" ]; then
    echo "Usage: mise run copilot <project> [--worktree <branch> [--start-point <ref>]] [--] [copilot arguments...]"
    exit 1
fi

if [ ! -f "$MCP_CONFIG" ]; then
    echo "MCP configuration not found: $MCP_CONFIG"
    exit 1
fi

if ! command -v copilot >/dev/null 2>&1; then
    echo "GitHub Copilot CLI is not installed or is not on PATH."
    exit 1
fi

shift
resolve_agent_project "$WORKSPACE_ROOT" "$PROJECT" "$@"

AGENT_BRANCH="$(git -C "$AGENT_PROJECT_DIR" branch --show-current 2>/dev/null || true)"
[ -n "$AGENT_BRANCH" ] || AGENT_BRANCH="detached"
export WORKSPACE_AGENT_HARNESS="copilot"
export WORKSPACE_AGENT_ID="$WORKSPACE_AGENT_HARNESS:$PROJECT:$AGENT_BRANCH"

COPILOT_MCP_CONFIG="$(node -e '
const fs = require("fs");
const config = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
delete config.mcpServers.github;
process.stdout.write(JSON.stringify(config));
' "$MCP_CONFIG")"

export COPILOT_CUSTOM_INSTRUCTIONS_DIRS="$WORKSPACE_ROOT${COPILOT_CUSTOM_INSTRUCTIONS_DIRS:+,$COPILOT_CUSTOM_INSTRUCTIONS_DIRS}"

cd "$AGENT_PROJECT_DIR"
exec copilot --add-dir "$WORKSPACE_ROOT" --plugin-dir "$WORKSPACE_ROOT" \
    --additional-mcp-config "$COPILOT_MCP_CONFIG" ${AGENT_ARGS+"${AGENT_ARGS[@]}"}
