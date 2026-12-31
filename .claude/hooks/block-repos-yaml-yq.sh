#!/usr/bin/env bash
# PreToolUse hook (Bash matcher): deny yq writes to repos.yaml. yq rewrites the
# whole file and drops the blank lines between entries; the add-repo, edit-repo
# and rm-repo tasks put them back and validate the entry.
set -euo pipefail

cmd=$(jq -r '.tool_input.command // empty')
[ -n "$cmd" ] || exit 0

grep -Eq '(^|[^[:alnum:]_-])yq([[:space:]]|$)' <<< "$cmd" || exit 0
grep -q 'repos\.yaml' <<< "$cmd" || exit 0
grep -Eq '[[:space:]](--inplace|-[[:alpha:]]*i[[:alpha:]]*)([[:space:]=]|$)|(>|tee[[:space:]]|mv[[:space:]]|cp[[:space:]]|sponge[[:space:]])[^;&|]*repos\.yaml' <<< "$cmd" || exit 0

jq -n '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: "Blocked: yq rewrites repos.yaml and strips the blank lines between entries. Use mise run add-repo, edit-repo or rm-repo with every value as a flag (mise run <task> --help lists them); they work from any checkout in the workspace."
  }
}'
