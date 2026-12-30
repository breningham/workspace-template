#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(dirname "$SCRIPT_DIR")"
PROJECT="${1:-}"
CODEX_CONFIG="$WORKSPACE_ROOT/.codex/config.toml"

source "$SCRIPT_DIR/_agent-project.sh"

if [ -z "$PROJECT" ]; then
    echo "Usage: mise run codex <project> [--worktree <branch> [--start-point <ref>]] [--] [codex arguments...]"
    exit 1
fi

if [ ! -f "$CODEX_CONFIG" ]; then
    echo "Codex configuration not found: $CODEX_CONFIG"
    exit 1
fi

if ! command -v codex >/dev/null 2>&1; then
    echo "Codex CLI is not installed or is not on PATH."
    exit 1
fi

shift
resolve_agent_project "$WORKSPACE_ROOT" "$PROJECT" "$@"

AGENT_BRANCH="$(git -C "$AGENT_PROJECT_DIR" branch --show-current 2>/dev/null || true)"
[ -n "$AGENT_BRANCH" ] || AGENT_BRANCH="detached"
export WORKSPACE_AGENT_HARNESS="codex"
export WORKSPACE_AGENT_ID="$WORKSPACE_AGENT_HARNESS:$PROJECT:$AGENT_BRANCH"

MCP_OVERRIDES=$(python3 - "$CODEX_CONFIG" <<'PYCODE'
import json
import sys
import tomllib


def toml_value(value):
    if isinstance(value, dict):
        return "{ " + ", ".join(json.dumps(key) + " = " + toml_value(item) for key, item in value.items()) + " }"
    return json.dumps(value)


with open(sys.argv[1], "rb") as config_file:
    servers = tomllib.load(config_file).get("mcp_servers", {})
for name, config in servers.items():
    print("mcp_servers." + name + "=" + toml_value(config))
PYCODE
)
MCP_ARGS=()
while IFS= read -r override; do
    [ -z "$override" ] || MCP_ARGS+=(-c "$override")
done <<< "$MCP_OVERRIDES"

cd "$WORKSPACE_ROOT"
exec codex ${MCP_ARGS+"${MCP_ARGS[@]}"} --cd "$AGENT_PROJECT_DIR" ${AGENT_ARGS+"${AGENT_ARGS[@]}"}
