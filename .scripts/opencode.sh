#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(dirname "$SCRIPT_DIR")"
PROJECT="${1:-}"
OPENCODE_CONFIG_FILE="$WORKSPACE_ROOT/.opencode.json"

source "$SCRIPT_DIR/_agent-project.sh"

if [ -z "$PROJECT" ]; then
    echo "Usage: mise run opencode <project> [--worktree <branch> [--start-point <ref>]] [--] [opencode arguments...]"
    exit 1
fi

if [ ! -f "$OPENCODE_CONFIG_FILE" ]; then
    echo "OpenCode configuration not found: $OPENCODE_CONFIG_FILE"
    exit 1
fi

if ! command -v opencode >/dev/null 2>&1; then
    echo "OpenCode CLI is not installed or is not on PATH."
    exit 1
fi

shift
resolve_agent_project "$WORKSPACE_ROOT" "$PROJECT" "$@"

AGENT_BRANCH="$(git -C "$AGENT_PROJECT_DIR" branch --show-current 2>/dev/null || true)"
[ -n "$AGENT_BRANCH" ] || AGENT_BRANCH="detached"
export WORKSPACE_AGENT_HARNESS="opencode"
export WORKSPACE_AGENT_ID="$WORKSPACE_AGENT_HARNESS:$PROJECT:$AGENT_BRANCH"

export OPENCODE_CONFIG="$OPENCODE_CONFIG_FILE"

# OpenCode only discovers project skills up to the child repo's git root, so
# inject the workspace skill directories (absolute paths — skills.paths
# resolves relative paths against the CWD) as a runtime config override.
OPENCODE_SKILLS_CONFIG="$(node -e '
process.stdout.write(JSON.stringify({
    skills: { paths: [process.argv[1] + "/.claude/skills", process.argv[1] + "/.agents/skills"] },
}))
' "$WORKSPACE_ROOT")"
export OPENCODE_CONFIG_CONTENT="$OPENCODE_SKILLS_CONFIG"

cd "$WORKSPACE_ROOT"
exec opencode "$AGENT_PROJECT_DIR" ${AGENT_ARGS+"${AGENT_ARGS[@]}"}
