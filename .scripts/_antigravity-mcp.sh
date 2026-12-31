#!/bin/bash
# Starts one Antigravity MCP server with the workspace's mise tools and
# mise.local.toml secrets, in the checkout Antigravity opened. Antigravity
# started from the Dock has no mise PATH and does not expand ${VAR}, so this
# script loads the mise environment and expands ${VAR} in each argument.
# Written into .agents/mcp_config.json by mcp.py (`mise run mcp`).
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="/opt/homebrew/bin:$HOME/.local/bin:$PATH"
eval "$(mise -C "$WORKSPACE_ROOT" env -s bash)"

expand_vars() {
    local value=$1
    while [[ $value =~ \$\{([A-Za-z_][A-Za-z0-9_]*)\} ]]; do
        value=${value//"${BASH_REMATCH[0]}"/"${!BASH_REMATCH[1]:-}"}
    done
    printf '%s' "$value"
}

args=()
for arg in "$@"; do
    args+=("$(expand_vars "$arg")")
done

exec "${args[@]}"
