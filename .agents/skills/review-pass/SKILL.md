---
name: review-pass
description: Run read-only review (code-reviewer, optional simplifier, browser-reviewer for UI, cross-provider second reviewer on high-risk diffs) in grouped T3 threads. Supports delta re-reviews.
argument-hint: "[--skip-simplifier] [--second-reviewer] [ticket ID, plan path, prior findings + fix delta, then per repo: worktree path, branch, base, head SHA, verification results, review focus]"
---

# Review pass

Coordinate one read-only review pass without reviewing or simplifying code
yourself. In T3 Code, running `review-pass` authorizes launching and grouping
top-level review threads per `docs/T3-ORCHESTRATION.md`. Outside T3, dispatch
native reviewer subagents inline in parallel (never from a fork).

## Execution context

$ARGUMENTS

If empty, review the current directory's repo: its current branch against
the repo's default branch (`git symbolic-ref --short refs/remotes/origin/HEAD`),
using `git merge-base` as the base. Verification results are "not supplied".

## Steps

1. Confirm every worktree path exists and its branch and `HEAD` match the
   handoff. Report a mismatch instead of reviewing a different checkout.
2. **Select the applicable reviewers** (read-only; never edit, commit, or push;
   given ticket ID, plan path when supplied, worktree paths, branches, and
   `<base>...<head>`):
   - **Primary `code-reviewer`** (always): pass verification results,
     `Review Focus`, and—on a delta re-review—prior findings, dispositions, and
     `<prev-head>..<head>`. Follows `.agents/agents/code-reviewer.md` and
     `.agents/fragments/review-rubric.md`.
   - **`code-simplifier`** (report-only): skip when `--skip-simplifier` was
     passed or this is a delta re-review. Follows
     `.agents/agents/code-simplifier.md`.
   - **`browser-reviewer`**: only when the diff (or fix delta) touches browser
     UI code or the plan marks a browser check required. Follows
     `.agents/agents/browser-reviewer.md`.
   - **Second-model cross-provider reviewer**: in T3 Code when
     `--second-reviewer` is requested **or** the diff touches high-risk areas
     (auth/permissions, payments, database migrations, IAM/infra/deploy
     workflows, shared packages). Pair a _different_ provider from the primary
     reviewer per `docs/T3-ORCHESTRATION.md` (default: Codex `gpt-6.3-astra` at
     `high` reasoning when primary is Claude Opus; Claude Opus or Antigravity
     Gemini Neon if primary is Codex or a provider is unavailable). Same
     handoff and rubric as `code-reviewer`.
3. **Dispatch:**
   - **In T3 Code:** call `orchestrator_capabilities` once if not yet called in
     this thread.
     - On a **new review pass**, launch each applicable reviewer as a top-level
       read-only thread via `t3_thread_launch` (`notifyOnCompletion: true`,
       deterministic `clientRequestId`), joined to the caller's T3 group via
       `t3_thread_group` (creating a group if none exists). Single-repo passes
       bind `projectId` to the canonical repo project with
       `workspaceStrategy: { type: "existing_worktree", worktreePath }`;
       multi-repo passes launch in the workspace shell project (`root`) with
       exact absolute worktree paths in the prompt. Title clearly, e.g.
       `<TICKET-ID> Review · Claude`, `<TICKET-ID> Review · Codex`,
       `<TICKET-ID> Review · Browser`.
     - On a **delta re-review**, reuse the **existing** reviewer thread(s) via
       `t3_thread_send`, passing prior findings, dispositions,
       `<prev-head>..<new-head>`, and `<base>...<new-head>`.
     - End your turn to wake reactively when all threads complete, then read
       every report with `t3_thread_read`.
   - **Outside T3:** spawn all applicable native reviewer subagents in one
     message so they run in parallel, and wait for all to report.
     If a launch or spawn fails, stop and report the error verbatim; never review
     the code yourself.
4. **Merge the reports:**
   - Copy primary `code-reviewer`'s findings and `VERDICT:` line verbatim.
   - Copy the second-model reviewer's findings and verdict verbatim under its
     own heading; mark each finding the primary reviewer missed and flag any
     `Blocking: yes` or High/Critical miss for the caller's fix decision.
     Primary `code-reviewer`'s `VERDICT:` stays the primary verdict line.
   - Copy `browser-reviewer`'s findings and `BROWSER:` line verbatim, or
     `BROWSER: SKIPPED` when not applicable.
   - If `code-simplifier` ran: accept High/Medium items in scope that do not
     conflict with reviewer findings or safety/AC checks; drop the rest with
     one line each. Otherwise write `Skipped`.

## Report

Produce only:

1. `Spawns:` each reviewer launched (with verbatim T3 thread link in T3 Code),
   provider/model, and status or error.
2. `## Review`: primary `code-reviewer` findings and `VERDICT:` line verbatim.
3. `## Second reviewer`: only when one ran.
4. `## Browser`: `browser-reviewer` checks, findings, and `BROWSER:` line
   verbatim, or `BROWSER: SKIPPED`.
5. `## Accepted simplifications`: grouped by repo, `None`, or `Skipped`.
6. `## Dropped simplifications`: one line each, or `None`.
