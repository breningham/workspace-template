#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(dirname "$SCRIPT_DIR")"
PROJECT="${1:-}"
MCP_CONFIG="$WORKSPACE_ROOT/.mcp.json"

source "$SCRIPT_DIR/_agent-project.sh"

if [ -z "$PROJECT" ]; then
    echo "Usage: mise run claude <project> [--worktree <branch> [--start-point <ref>]] [--] [claude arguments...]"
    exit 1
fi

if [ ! -f "$MCP_CONFIG" ]; then
    echo "MCP configuration not found: $MCP_CONFIG"
    exit 1
fi

if ! command -v claude >/dev/null 2>&1; then
    echo "Claude CLI is not installed or is not on PATH."
    exit 1
fi

shift
resolve_agent_project "$WORKSPACE_ROOT" "$PROJECT" "$@"

AGENT_BRANCH="$(git -C "$AGENT_PROJECT_DIR" branch --show-current 2>/dev/null || true)"
[ -n "$AGENT_BRANCH" ] || AGENT_BRANCH="detached"
export WORKSPACE_AGENT_HARNESS="claude"
export WORKSPACE_AGENT_ID="$WORKSPACE_AGENT_HARNESS:$PROJECT:$AGENT_BRANCH"

PROJECT_PLUGIN_DIRS="$(
    cd "$WORKSPACE_ROOT"
    claude plugin list --json | node -e '
const fs = require("fs");
const projectPath = process.argv[1];
const plugins = JSON.parse(fs.readFileSync(0, "utf8"));
for (const plugin of plugins) {
    if (plugin.enabled && plugin.projectPath === projectPath && plugin.installPath) {
        console.log(plugin.installPath);
    }
}
' "$WORKSPACE_ROOT"
)"

PLUGIN_ARGS=()
while IFS= read -r plugin_dir; do
    [ -z "$plugin_dir" ] || PLUGIN_ARGS+=(--plugin-dir "$plugin_dir")
done <<< "$PROJECT_PLUGIN_DIRS"

cd "$AGENT_PROJECT_DIR"
exec claude --add-dir "$WORKSPACE_ROOT" --mcp-config "$MCP_CONFIG" \
    ${PLUGIN_ARGS+"${PLUGIN_ARGS[@]}"} ${AGENT_ARGS+"${AGENT_ARGS[@]}"}
