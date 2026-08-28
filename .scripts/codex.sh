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

cd "$WORKSPACE_ROOT"
exec codex --cd "$AGENT_PROJECT_DIR" ${AGENT_ARGS+"${AGENT_ARGS[@]}"}
