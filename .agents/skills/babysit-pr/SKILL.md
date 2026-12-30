---
name: babysit-pr
description: >-
  Watch your open PR(s) through review: triage comments and CI, apply valid
  fixes via a worker + review-pass, push, and draft replies for approval.
argument-hint: "<PR number or URL> [repo]"
---

# Babysit PR

One pass over your open PR (or PR stack): triage what changed since the last
pass, fix what is valid, draft replies for everything else, and report. In T3
Code, link and watch with `watch_pull_request` after the first pass and run
one pass per wake; running `babysit-pr` authorizes grouped T3 worker/review
threads per `docs/T3-ORCHESTRATION.md`. Outside T3, watch via `/loop`.

Invoking this skill authorizes pushing fix commits to the PR's own branch. It
is not authority to speak for the user: every reply stays a draft until
approved.

## Target

$ARGUMENTS

Resolve the PR with `gh pr view` (number or URL, plus repo when given). Map its
repository to `repos.yaml`. If merged or closed, report that and stop watching
(in T3 Code, call `unwatch_pull_request`).

**Stacked PRs:** watch an entire stack from **one** thread using
`link_pull_requests` rather than spawning separate babysitter threads per PR
that race on rebases.

## Pass

1. **Read the state.**
   - Unresolved review threads with every comment (GraphQL `reviewThreads`),
     plus review bodies and top-level comments newer than the user's last
     comment (including bots such as Copilot).
   - CI checks (`gh pr checks`) and whether the branch conflicts with its base.
   - Scope: PR description, linked ticket, and `docs/plans/<TICKET-ID>.md`
     when present.
   - Drafts from an earlier pass awaiting approval: carry them forward.
2. **Triage** each new comment as exactly one of:
   - **Fix** — valid and inside the PR's scope.
   - **Scope push-back** — beyond the ticket; reply offering a follow-up
     ticket.
   - **Disagree** — wrong or would break something; reply with evidence
     (`file:line`, test, ticket, or convention).
   - **Answer** — question with no code change.
   - **Done** — already addressed; reply with the commit.

   Read the code before deciding. Run a quick lookup (or `codebase-investigator`
   for deep structure) when validity is unclear. A settled decision recorded
   in an ADR or in workspace memory (when the workspace configures a memory
   server; see `docs/WORKSPACE-REFERENCE.md`) is Disagree, not Fix.

3. **Fix**, when there are Fix items or failing CI checks:
   - Create or resolve the PR branch's inline worktree with
     `mise run wt add <repo> <branch>` from the workspace root; never switch
     the canonical checkout.
   - Pass the Fix items and CI failure output verbatim as a fix contract
     (worktree path, branch, commit fixes, never push):
     - **In T3 Code:** launch a repo-scoped Worker thread via
       `t3_thread_launch` (`projectId` set to canonical repo project,
       `workspaceStrategy: { type: "existing_worktree", worktreePath }`,
       `notifyOnCompletion: true`, grouped via `t3_thread_group`) following
       `.agents/agents/frontend-worker.md` or `service-worker.md` plus
       `worker-core.md`. Reuse that Worker thread across passes with
       `t3_thread_send`.
     - **Outside T3:** dispatch `frontend-worker` or `service-worker`.
   - For substantive fix commits, run `code-simplifier` in apply + verify +
     commit mode on `<pre-fix-head>...HEAD` (top-level grouped thread in T3).
   - Run `review-pass --skip-simplifier` on the new commits only (base: head
     before fixes). On `REQUEST_CHANGES`, `BLOCK`, or `BROWSER: FAIL`, send
     findings back to the Worker thread and run a delta `review-pass`. Max 2
     cycles, then stop and escalate.
   - Push once review passes (`git -C <worktree> push`). If behind or
     conflicted, rebase and push with `--force-with-lease` while private; once
     history is frozen (the branch landed on a long-lived branch), merge the
     base in instead.
4. **Draft replies** in the user's own wording, one per thread or comment,
   short and specific. A Fix reply names the commit.
5. **Report** in an ADHD-friendly batch (aligned with
   `docs/T3-ORCHESTRATION.md`):
   - **Summary line:** pushed SHA(s), CI state, and worker/review thread links.
   - **Draft replies table:** thread link | triage label | draft reply (offer
     won't-fix resolution for Disagree / Scope push-back).
   - **Escalations:** only if any.
   - **Next action:** one concrete approval ask.

   Post only the drafts the user approves, as edited. After posting, resolve
   threads whose fix was pushed and approved won't-fix threads; leave all other
   threads open.

## Guardrails

- Never merge, enable auto-merge, mark ready, or request reviewers.
- Post, edit, or resolve nothing on the PR without the user's approval (only
  pushing fix commits to the PR's own branch is pre-authorized).
- Keep history intact once frozen (step 3); push only to the PR's own branch.
- Follow the target repo's branch model.
- Zero agent attribution in commits or replies.
- Keep scope inside the ticket.
