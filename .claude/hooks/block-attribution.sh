#!/usr/bin/env bash
# PreToolUse hook (Bash matcher): deny git commit / gh pr commands that carry
# agent attribution. AGENTS.md forbids co-author trailers and generated-by
# footers on commits and PRs in every repo of this workspace.
set -euo pipefail

cmd=$(jq -r '.tool_input.command // empty')
[ -n "$cmd" ] || exit 0

if grep -Eq '(^|[^[:alnum:]_-])git([[:space:]].*)?[[:space:]](commit|merge|rebase)([[:space:]]|$)|(^|[^[:alnum:]_-])gh([[:space:]].*)?[[:space:]]pr[[:space:]]+(create|edit|merge)([[:space:]]|$)' <<< "$cmd" \
   && grep -Eiq 'co-authored-by:.*(claude|anthropic)|claude-session:|generated with \[?claude|🤖' <<< "$cmd"; then
  jq -n '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "Blocked: agent attribution (Co-Authored-By / Claude-Session / Generated with) is not allowed on commits or PRs in this workspace (AGENTS.md). Re-run without the trailer or footer."
    }
  }'
fi
