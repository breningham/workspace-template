#!/usr/bin/env bash
# Print the latest GitHub Copilot review on a PR as markdown: the summary body
# (verdict, overview, file summaries, suppressed comments) followed by every
# inline comment Copilot left. Lines are shown as reviewed (originalLine, the
# commit Copilot reviewed) and as they sit on the current head.
#
#   copilot-review.sh <owner/repo> <pr-number>
set -euo pipefail

REPO="${1:?usage: copilot-review.sh <owner/repo> <pr-number>}"
PR="${2:?usage: copilot-review.sh <owner/repo> <pr-number>}"
OWNER="${REPO%%/*}"
NAME="${REPO##*/}"

review="$(gh api "repos/$REPO/pulls/$PR/reviews" --paginate \
  --jq '[.[] | select(.user.login == "copilot-pull-request-reviewer[bot]")] | last')"

if [[ -z "$review" || "$review" == "null" ]]; then
  echo "No Copilot review found on $REPO#$PR."
  exit 0
fi

printf '# Copilot review %s on %s#%s (%s, commit %s)\n\n' \
  "$(jq -r .id <<<"$review")" "$REPO" "$PR" "$(jq -r .submitted_at <<<"$review")" \
  "$(jq -r '.commit_id[0:12]' <<<"$review")"
jq -r .body <<<"$review" | sed '/^💡 <a href/,$d'
printf '\n# Inline comments\n\n'

gh api graphql --paginate -F owner="$OWNER" -F name="$NAME" -F pr="$PR" -f query='
  query($owner: String!, $name: String!, $pr: Int!, $endCursor: String) {
    repository(owner: $owner, name: $name) {
      pullRequest(number: $pr) {
        reviewThreads(first: 100, after: $endCursor) {
          pageInfo { hasNextPage endCursor }
          nodes {
            isResolved isOutdated path line originalLine
            comments(first: 1) { nodes { author { login } body } }
          }
        }
      }
    }
  }' --jq '
  .data.repository.pullRequest.reviewThreads.nodes[]
  | select(.comments.nodes[0].author.login | test("copilot"; "i"))
  | "--- \(.path):\(.originalLine) (now \(.line // "outdated")) resolved=\(.isResolved) outdated=\(.isOutdated)\n\(.comments.nodes[0].body)\n"'
