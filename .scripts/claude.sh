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

# --agent <name> drives the main thread, but the agent's front matter does not
# reach it, so pass its model and effort unless the caller already did.
AGENT_NAME=""
AGENT_FLAGS=()
for ((i = 0; i < ${#AGENT_ARGS[@]}; i++)); do
    [ "${AGENT_ARGS[$i]}" = "--agent" ] && AGENT_NAME="${AGENT_ARGS[$((i + 1))]:-}"
done
AGENT_FILE="$WORKSPACE_ROOT/.claude/agents/$AGENT_NAME.md"
if [ -n "$AGENT_NAME" ] && [ -f "$AGENT_FILE" ]; then
    for field in model effort; do
        grep -qx -- "--$field" <<< "$(printf '%s\n' ${AGENT_ARGS+"${AGENT_ARGS[@]}"})" && continue
        value="$(yq --front-matter=extract ".$field // \"\"" "$AGENT_FILE")"
        [ -z "$value" ] || AGENT_FLAGS+=("--$field" "$value")
    done
fi

cd "$AGENT_PROJECT_DIR"
exec claude --add-dir "$WORKSPACE_ROOT" --mcp-config "$MCP_CONFIG" \
    --settings '{"attribution":{"commit":"","pr":""}}' \
    ${AGENT_FLAGS+"${AGENT_FLAGS[@]}"} \
    ${PLUGIN_ARGS+"${PLUGIN_ARGS[@]}"} ${AGENT_ARGS+"${AGENT_ARGS[@]}"}
