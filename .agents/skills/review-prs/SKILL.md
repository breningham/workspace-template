---
name: review-prs
description: >-
  Review teammates' open PRs requesting your review in grouped T3 threads (one
  thread per PR, parallel cross-provider reviewers, delta re-reviews, draft
  replies). Use for "review PRs waiting on me", "review PR #123", or
  `/review-prs`; use babysit-pr for your own PRs and pr-review for Copilot
  benchmarks.
argument-hint: "[PR URL/number | repo | author]"
---

# Review PRs — thread-per-PR multi-model review

Coordinate read-only reviews of teammates' PRs where the user is requested as
a reviewer. In T3 Code, running `/review-prs` authorizes launching and grouping
top-level T3 review threads per `docs/T3-ORCHESTRATION.md`.

## Boundaries

- Strictly read-only on code and external state until the user approves draft
  reviews. Never edit PR code, push, merge, approve, post comments, or resolve
  threads without explicit approval.
- Zero agent attribution in drafted comments or reviews.

## Step 0 — Discover & filter PRs

- If specific PRs, a repo, or an author are passed in `$ARGUMENTS`, resolve
  each via `gh pr view`.
- Otherwise list open PRs awaiting the user's review with
  `gh search prs --review-requested=@me --state=open --json repository,number,title,url,author,isDraft`.
  Keep only PRs whose repository is in `repos.yaml`, exclude bot authors, and
  label Draft PRs clearly.
- If more than 5 PRs match with no filter, show the list and confirm the batch
  before launching threads to protect provider quota.

## Step 1 — Group & prepare worktrees (in Orchestrator)

1. In T3 Code, call `orchestrator_capabilities` once and put this Orchestrator
   thread into a new T3 group via `t3_thread_group` (name:
   `PR reviews · <topic or date>`, Lucide icon `git-pull-request` with an
   unused color).
2. For each PR, prepare its checkout **before** launching reviewers so parallel
   reviewers never race on installs or test stale dependencies:
   - Confirm the repo is checked out in `repos.yaml` (report and skip any
     `checkout: false` repo unless asked).
   - Create or update a clean inline worktree at the PR's exact `headRefOid`:
     `mise run wt add <repo> <headRefName>` (verify clean `git status --short`
     and `HEAD == headRefOid`).
   - Compute `BASE_SHA` via `git -C <worktree> merge-base origin/<baseRefName> HEAD`.
   - Install dependencies once in the worktree with the repo's own install
     command (for example `npm ci`), when the repo has dependencies.
   - Read existing PR threads, reviews (including Copilot), and CI status via
     `gh pr view` / `gh pr checks` so reviewers have full context.

## Step 2 — Launch one top-level T3 thread per PR

Launch all PR review threads in parallel with `t3_thread_launch`
(`notifyOnCompletion: true`, deterministic `clientRequestId`), and add each to
the batch's T3 group via `t3_thread_group`:

- `title`: `Review PR #<n> · <repo> (<ticket-or-short-title>)`
- `reviewPullRequest`: `<PR URL>` (binds the PR and auto-settles the thread on
  merge)
- Prompt each thread as a **strictly read-only review coordinator** with:
  - Target metadata: repo, PR URL/title/author/draft flag, base branch, head
    branch, `headRefOid`, `BASE_SHA`, absolute worktree path, CI status, and
    existing Copilot/human thread notes.
  - Instruction to call `orchestrator_capabilities` once, spawn **two
    independent reviewers from different providers** in parallel (default:
    Claude Opus `high` + Codex `gpt-6.3-astra` `high`, plus `browser-reviewer`
    for browser UI diffs) following `.agents/agents/code-reviewer.md`,
    `.agents/fragments/review-rubric.md`, the convention docs that `AGENTS.md`
    lists for this kind of work, when any exist, and repo-local instructions
    (`AGENTS.md`, `CLAUDE.md`, `.github/`).
  - Instruction to wait reactively, resolve any conflicts against the actual
    code in the worktree, and return a merged report (`Spawns`, `Comparison` of
    agreed / single-reviewer / conflicted findings, verbatim per-reviewer
    findings + `VERDICT:` lines, and a concise bottom-line recommendation).

End your turn to wake reactively as PR threads finish.

## Step 3 — Triage Rundown & draft reviews

Once threads finish, read each with `t3_thread_read` and present one scannable
**PR Triage Rundown** (per `docs/T3-ORCHESTRATION.md`):

- **Action Needed** vs **Ready to Approve** table: PR link | T3 thread link |
  Primary verdict | Second verdict | Recommended GitHub action | Top finding.
- Concise, evidence-backed GitHub review drafts (inline notes + review body) in
  the user's own wording — no AI tells and no mention of internal review
  scaffolding.
- One concrete next action asking which drafts to post (and as `APPROVE`,
  `COMMENT`, or `REQUEST_CHANGES`).

Post only the exact drafts the user approves.

## Step 4 — Delta re-review rounds

When an author pushes fixes to a reviewed PR:

1. Fetch and advance the inline worktree to the new `headRefOid`; re-run the
   install only if lockfiles changed.
2. Compute `<prev-head>..<new-head>` and send a delta re-review prompt to that
   PR's **existing T3 review thread** via `t3_thread_send` with the prior
   findings, asking both reviewers to confirm fixes and check for new
   regressions.
3. Update the Orchestrator Triage Rundown when the thread completes.

## Step 5 — Cleanup

Threads launched with `reviewPullRequest` settle automatically when their PR
merges. Sweep finished review worktrees with `mise run wt sweep`.
