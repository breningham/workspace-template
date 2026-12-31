---
name: ticket
description: >-
  Run a tracker ticket end-to-end via grouped T3 threads: intake, grill, plan,
  build, simplify, review, PR, and closure. Triggers on "work on <TICKET-ID>",
  "/ticket <ID>", or "/ticket close <ID>".
argument-hint: "<TICKET-ID> | close <TICKET-ID>"
---

<!-- Body inlined from the shared definition by `mise run agents` — edit the source file, not this block. -->
<!-- BEGIN include: .agents/skills/ticket.md -->

# /ticket — ticket workflow loop

Drive a ticket end-to-end: intake → grill → plan → build → simplify → review →
PR → closure. This thread is the **Orchestrator thread**. In T3 Code, running
`/ticket` authorizes launching and grouping top-level T3 stage threads per
`docs/T3-ORCHESTRATION.md` (read it first on every T3 run for grouping,
`existing_worktree`, wait/wake, provider routing, and rundown rules). Outside
T3, keep the CLI worker and native subagent fallback.

## Invocation

- `/ticket <TICKET-ID>` — run the loop for a ticket (e.g. `/ticket PROJ-123`).
- `/ticket close <TICKET-ID>` — wrap up after the user reports the merge.

## Rules (all stages)

- Never merge a PR. Stop after opening it.
- Never treat a PR, merge, or non-production deployment as authority to release
  to production.
- Never post a tracker comment, PR comment, or review without an explicit ask
  from the user.
- No agent attribution anywhere: commits, PR titles, PR bodies.
- Stage threads cannot talk to the user. Anything needing a human answer comes
  back to you; ask with the host's blocking question tool (or numbered prose
  options if unavailable), then resume the thread with `t3_thread_send`. Stage
  1 is the exception — it runs in the `grilling` skill's prose round format.
- If any stage fails twice for the same reason, stop and escalate to the user
  with the evidence rather than retrying blind.
- Multi-repo tickets: Stage 3 builds repo sections in parallel waves by their
  `Depends on` lines; Stage 4 simplifies per repo and reviews every repo in one
  pass; Stage 5 opens one PR per repo, each from its own ticket branch.
- Never retain secrets or routine narration in workspace memory.

## Stage 0 — Intake

1. Read the ticket from the workspace's tracker: summary, description,
   acceptance criteria, linked issues, and all comments. The default is a
   GitHub issue:
   `gh issue view <number> --repo <owner>/<repo> --json title,body,labels,comments`.
   When `AGENTS.md` names another tracker and its CLI, use that.
2. Search workspace memory (when the workspace configures a memory server; see
   `docs/WORKSPACE-REFERENCE.md`) for prior decisions on the ticket ID and each
   suspected repo. Skip this step when none is configured.
3. **In T3 Code:** call `orchestrator_capabilities` once and put this
   Orchestrator thread into a new T3 thread group via `t3_thread_group`
   (`<TICKET-ID>: <short title>`, Lucide icon with an unused color). Reuse
   this exact group object for every stage thread launched below.
4. Run quick recon (`scout` inline for a single repo; optional
   `<TICKET-ID> Scout` thread for wide multi-repo tickets). Continue to Stage 1
   while wide recon runs.

## Stage 1 — Grill

Run the `grilling` and `domain-modeling` skills together (same pair as
`grill-with-docs`) to completion in this Orchestrator thread: prose rounds of
numbered questions, each with a recommended answer, until the frontier is empty
and the user confirms shared understanding.

Seed the first round from the ticket's own gaps and any scout gaps/risks.
Facts are yours to find (run quick read-only lookups rather than asking);
decisions are the user's.

Leave none of these unsettled: explicit out of scope, target environments,
constraints (deadlines, compatibility, rollout), and definition of done.

Commit any new `GLOSSARY.md` terms or ADRs on the workspace shell's default
branch.

When confirmed, produce the intake contract:

```
# IntakeContract

Ticket: <ID> — <title>
Goal: <one sentence>
Repos: <repos.yaml names>
Acceptance criteria:
- ...
Constraints: <bullets or None>
Out of scope: <bullets or None>
User answers:
- Q: ... A: ...
Definition of done: <bullets>
```

## Stage 2 — Plan

1. Wait for scout if still running, then plan from the IntakeContract and
   scout report:
   - **In T3 Code:** launch a top-level **`<TICKET-ID> Plan`** thread in the
     workspace shell project via `t3_thread_launch` (`notifyOnCompletion: true`,
     added to the ticket's T3 group), instructing it to read and follow
     `.agents/agents/planner.md`, write `docs/plans/<TICKET-ID>.md`, and return
     the path, summary, and flag lines. End your turn to wake reactively, then
     read the result with `t3_thread_read`.
   - **Outside T3:** dispatch `planner` directly.
     The plan is local, git-ignored working state; never stage or commit it.
2. `FLAG: blocking-questions` → resolve each Blocking open question with the
   user, then send the answers back to the **same `<TICKET-ID> Plan` thread**
   via `t3_thread_send` (or re-dispatch outside T3) to amend the plan.
3. **GATE:** present a scannable **Plan Rundown** (per
   `docs/T3-ORCHESTRATION.md`: TL;DR, Plan thread link, Simplest Route, Seams
   under test, Branching/PR per repo, open risks). For high-risk or cross-repo
   plans, offer a quick second-model plan review thread before coding. On
   revise, send feedback to the Plan thread via `t3_thread_send`. Approve
   before any code.
4. `FLAG: context-heavy <repo>` → after approval, dispatch `briefing-agent`
   (top-level `<TICKET-ID> Brief · <repo>` thread in T3, or subagent outside
   T3); its WorkerBrief replaces the plan section as that worker's contract.

## Stage 3 — Build

Build in waves. Each wave is every unbuilt section whose `Depends on` sections
are all built. Run steps 1–2 for every section in the wave, launch step 3 in
parallel across the wave, wait reactively for all outcomes, then run step 4.
A plan without `Depends on` lines builds one section per wave, in plan order.

1. Resolve the ticket branch's checkout with `git worktree list --porcelain` in
   the target repo. If absent, create it from the plan's starting ref with
   `mise run wt add <repo> <branch> <start-ref>` at the workspace root. Avoid
   switching another session's checkout to accommodate a ticket.
2. Verify the worktree's branch and working-tree status. Preserve existing
   changes and report ownership conflicts rather than absorbing them.
3. Write the section's contract (plan section or WorkerBrief) and execution
   context — absolute worktree path, ticket branch, starting ref, review base,
   and instruction to commit there (never push) — to
   `docs/plans/<TICKET-ID>-files/<repo>-brief.md`. Use the section's `Worker`
   (`service-worker` or `frontend-worker`; default `frontend-worker` for
   browser UI code, `service-worker` otherwise).

   **In T3 Code:** look up the canonical repo project in `t3_project_list`
   (`workspaceRoot == <workspace-root>/<repo>`), registering it once with
   `t3_project_create` if absent (never create disposable per-ticket projects
   unless `existing_worktree` is rejected). Launch a top-level
   **`<TICKET-ID> Build · <repo>`** thread via `t3_thread_launch`
   (`projectId: <repo projectId>`,
   `workspaceStrategy: { type: "existing_worktree", worktreePath }`,
   `notifyOnCompletion: true`, added to the ticket's T3 group). Pass the
   brief file's full text plus the absolute paths of
   `.agents/agents/<worker>.md` and `.agents/fragments/worker-core.md`. Follow
   the fallback in `docs/T3-ORCHESTRATION.md` if `existing_worktree` is
   rejected; never pass `target.projectId` to local `delegate_task`. End your
   turn to wake reactively, then read reports with `t3_thread_read`.

   **Outside T3:** run the named worker as a headless background child session
   in that worktree:

   ```bash
   mise run claude <repo> --worktree <branch> -- -p --agent <worker> \
     --permission-mode auto --permission-prompts none \
     --output-format json --max-budget-usd 20 \
     < docs/plans/<TICKET-ID>-files/<repo>-brief.md \
     > docs/plans/<TICKET-ID>-files/<repo>-result.json \
     2> docs/plans/<TICKET-ID>-files/<repo>-result.err
   ```

   Read `jq -r .result` on exit; non-zero exit, `.is_error == true`, or empty
   `.result` is a stage failure (attach `.err` when escalating).

4. Record each repo's worktree path, branch, Build thread link (in T3), latest
   commit SHA, verification results, and notable decisions or gotchas. Post a
   short **Build Rundown**. A cross-repo escalation returns to Stage 2 once the
   rest of the wave reports; keep finished work.

Every subsequent dispatch carries the exact absolute worktree path, branch,
review base, and latest commit SHA.

## Stage 4 — Simplify & Review

Runs once after every repo section's build and mechanical gates (lint,
typecheck, build, tests) are green.

1. **Simplify before review.** For each built repo with substantive code
   changes, simplify in **apply + verify + commit** mode (`<review-base>...<head>`,
   apply High/Medium simplifications in scope, re-run lint/typecheck/scoped
   tests, commit on the ticket branch without pushing):
   - **In T3 Code:** launch a top-level **`<TICKET-ID> Simplify · <repo>`**
     thread via `t3_thread_launch` (`projectId: <repo projectId>`,
     `workspaceStrategy: { type: "existing_worktree", worktreePath }`,
     `notifyOnCompletion: true`, added to the ticket's T3 group) following
     `.agents/agents/code-simplifier.md`.
   - **Outside T3:** run `code-simplifier` in apply + verify + commit mode.
     Update each repo's recorded `HEAD` SHA and verification results if a
     simplification commit landed. Non-code diffs return `SIMPLIFY: SKIPPED`.
2. **Independent review pass.** Run `review-pass` with `--skip-simplifier`, the
   ticket ID, plan path, and per repo: absolute worktree path, branch, review
   base, latest SHA, verification results, and `Review Focus`. In T3 Code,
   `review-pass` launches grouped top-level Review threads (cross-provider on
   high-risk/cross-repo/requested diffs, plus Browser for UI diffs). A failed
   launch is a stage failure (see Rules).
3. **Branch on `VERDICT:`, `BROWSER:`, and second-reviewer blockers:**
   - `APPROVE` or `APPROVE_NON_BLOCKING`, `BROWSER:` not `FAIL`, and no
     unaddressed High/Critical or `Blocking: yes` finding from the second
     reviewer → Stage 5. Report `BROWSER: NOT_RUN` with its reason.
   - `REQUEST_CHANGES`, `BLOCK`, `BROWSER: FAIL`, or an unaddressed
     High/Critical/`Blocking: yes` second-reviewer finding → fix cycle
     (maximum 2):
     - Record each repo's `prev-head` before fixes.
     - Send verbatim Medium-or-higher and `Blocking: yes` findings (plus the
       reviewer's justification if findings are empty) to **only the affected
       repos' existing `<TICKET-ID> Build · <repo>` thread** via
       `t3_thread_send` (or Stage 3's CLI route outside T3), keeping the same
       worktree and branch, committing fixes without pushing.
     - Re-run delta-aware `review-pass --skip-simplifier` on **only the
       affected repos**: in T3 Code, send the prior findings, dispositions,
       `<prev-head>..<new-head>`, and `<review-base>...<new-head>` to the
       **existing Review thread(s)** via `t3_thread_send`. Skip browser review
       unless UI files changed or `BROWSER: FAIL` is being re-verified.
     - If unresolved after 2 fix cycles, STOP and escalate with the outstanding
       findings and justification.
4. Record the verdict, cycle count, and simplifications applied (or
   escalation).

## Stage 5 — PR & Final Rundown

1. Push from the verified worktree:
   `git -C <worktree> push -u origin <branch>`.
2. Open the PR with `gh pr create` inside `<worktree>` (never call T3's
   `pull_request_create` from the workspace root for a child repo): title per
   repo commit convention, base per the plan's Branching/PR, body from the repo
   PR template filled via the `pr` skill (Summary visual, Evidence, Merge
   Danger, plus `## Review notes` for non-blocking findings). No attribution,
   no bot labels.
3. In T3 Code, link every PR to this Orchestrator thread via
   `link_pull_request` or `link_pull_requests`.
4. Present the **Final Ticket Rundown** (per `docs/T3-ORCHESTRATION.md`: TL;DR,
   Stage map with verbatim T3 thread links and SHAs/verdicts, Key decisions,
   Verification & residual risk, and one Next action). STOP — merging and
   production release remain the user's.

## Close (`/ticket close <ID>`)

1. If the workspace has a memory server, save the durable outcome there: what
   shipped, the PR numbers, and any notable decision or gotcha. Skip this step
   when none is configured.
2. Write a concise ADR under `docs/adrs/` only if a durable cross-repo or
   workspace decision remains unrecorded.
3. Delete `docs/plans/<TICKET-ID>.md` and `docs/plans/<TICKET-ID>-files/`.
4. Remove clean, merged inline worktrees with
   `mise run wt rm <repo> <branch> -y` (ask first if dirty or unmerged), or
   sweep every finished worktree with `mise run wt sweep`.
5. **In T3 Code:** settle every finished thread in the ticket's group via
   `t3_thread_organize` (`action: "settle"`). Only delete a T3 project if a
   disposable worktree-only fallback project was registered for this ticket
   (keep canonical repo projects; ask before `force: true`).

<!-- END include -->
