#!/bin/bash
# Links the workspace's Claude subagents, skills and .mcp.json into the current
# checkout, approves the linked MCP servers in .claude/settings.local.json, and
# hides the links from git through the clone's local exclude file. Claude reads
# these from the session's project root and ~/.claude only, so sessions started
# outside `mise run claude` (T3 Code, a plain `claude`) would otherwise run
# without the fleet.
# Run from a checkout by repos.yaml's global setup_commands.
set -euo pipefail

WORKSPACE_ROOT="$(cd "$1" && pwd)"
EXCLUDE_FILE=$(git rev-parse --path-format=absolute --git-path info/exclude)
mkdir -p "$(dirname "$EXCLUDE_FILE")"

exclude() {
    grep -qxF "/$1" "$EXCLUDE_FILE" 2>/dev/null || printf '\n/%s\n' "$1" >> "$EXCLUDE_FILE"
}

link_entries() {
    local kind="$1" pattern="$2" source target linked=0
    mkdir -p ".claude/$kind"
    for source in "$WORKSPACE_ROOT"/.claude/$kind/$pattern; do
        [ -e "$source" ] || continue
        target=".claude/$kind/$(basename "$source")"
        if [ -e "$target" ] && [ ! -L "$target" ]; then
            echo "skipped $target: repo has its own"
            continue
        fi
        ln -sfn "$source" "$target"
        exclude "$target"
        linked=$((linked + 1))
    done
    echo "linked $linked $kind"
}

link_mcp() {
    local settings=".claude/settings.local.json"
    if [ -e .mcp.json ] && [ ! -L .mcp.json ]; then
        echo "skipped .mcp.json: repo has its own"
        return
    fi
    ln -sfn "$WORKSPACE_ROOT/.mcp.json" .mcp.json
    exclude .mcp.json
    [ -e "$settings" ] || echo '{}' > "$settings"
    jq --slurpfile mcp "$WORKSPACE_ROOT/.mcp.json" \
        '.enabledMcpjsonServers = ((.enabledMcpjsonServers // []) + ($mcp[0].mcpServers | keys) | unique)' \
        "$settings" > "$settings.tmp"
    mv "$settings.tmp" "$settings"
    exclude "$settings"
    echo "linked .mcp.json"
}

link_entries agents '*.md'
link_entries skills '*'
link_mcp
