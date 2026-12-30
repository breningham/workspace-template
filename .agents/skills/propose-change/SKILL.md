---
name: propose-change
description: Turn a rough idea into a grilled local ticket or vertical slices and drive plan, build, simplify, review, and PR without a tracker ticket.
argument-hint: "<idea or change description> | close <slug>"
disable-model-invocation: true
---

# /propose-change — side-project & ticket-less change workflow

Turn a raw idea into a sharp local ticket (or tracer-bullet slices) via
grilling and domain modeling, then run the delivery loop: grill → local ticket
→ plan → build → simplify → review → PR. No tracker ticket unless you opt in.

This thread is the **Orchestrator thread**. In T3 Code, running
`/propose-change` authorizes launching and grouping top-level T3 stage threads
per `docs/T3-ORCHESTRATION.md` (read it first on every T3 run).

## Invocation

- `/propose-change "<idea>"` — grill, write local ticket(s), then execute
  through PR.
- `/propose-change close <slug>` — clean up local ticket/plan files, save
  learnings, and settle the proposal's T3 threads.

## Rules (all stages)

- Skip the ticket tracker unless the user opts in.
- Never merge a PR. Stop after opening it.
- No agent attribution anywhere: commits, PR titles, PR bodies.
- Respect the target repo's branching, commit, and delivery rules.
- Keep local ticket and plan files in git-ignored `docs/plans/`; never stage or
  commit them.
- Escalate human questions back to this Orchestrator thread (prose rounds in
  Stage 1; the host's blocking question tool or numbered options in later
  stages). If any stage fails twice for the same reason, stop and escalate with
  evidence.

## Stage 0 — Seed & Scout

1. Read `$ARGUMENTS` and identify the target repo(s). If ambiguous at the
   workspace root, include repo scope in Stage 1's first round.
2. Search workspace memory (when the workspace configures a memory server; see
   `docs/WORKSPACE-REFERENCE.md`) for prior decisions on the repo and the idea;
   skip this when none is configured. Read the workspace `GLOSSARY.md`, when
   one exists, and relevant ADRs.
3. **In T3 Code:** call `orchestrator_capabilities` once and put this
   Orchestrator thread into a new T3 group via `t3_thread_group`
   (`<slug>: <short title>`, Lucide icon with an unused color).
4. Run quick recon (`scout` inline for single-repo; optional `<slug> Scout`
   thread for wide multi-repo). Proceed to Stage 1 while wide recon runs.

## Stage 1 — Extra Grill (`grill-with-docs`: `grilling` + `domain-modeling`)

Load the `grilling` and `domain-modeling` skills together and run prose rounds
(numbered questions, each with a recommended answer worded so "yes" accepts
it) until the frontier is empty and the user confirms shared understanding.

Find facts yourself rather than asking the user, pressure-test simplicity
toward the simplest route that delivers real value, and apply `domain-modeling`
for glossary pinning, concrete edge-case scenarios, code cross-checks, and
sparing ADRs.

Settle before ending Stage 1: problem & goal, explicit out of scope,
contracts/invariants, testing seams (load `codebase-design` if seam placement
is in question), constraints/rollout, and definition of done.

## Stage 2 — Build Local Ticket(s) & Gate

Wait for scout if still running, pick a concise `<slug>`, and synthesize:

- **Single focused change:** write `docs/plans/<slug>-ticket.md` with:
  `Ticket` (`<slug> — <title>`), `Goal`, `Repos`, `Problem`, `Solution`,
  `Acceptance criteria`, `Key decisions` (and ADRs written), `Proposed seams
under test`, `Constraints`, `Out of scope`, `User answers`, and `Definition of
done`.
- **Multi-part change:** break into numbered **tracer-bullet vertical slices**
  (each narrow, complete, independently verifiable). Present titles,
  `Blocked by` edges, and end-to-end behaviour until approved, then write
  `docs/plans/<slug>/<NN>-<slice-slug>.md` per slice.

**GATE:** present the local ticket (or slice list) and ask whether to:

1. **Execute now** — continue to Stage 3 (or the next unblocked slice), or
2. **Save ticket(s) only** — stop here.

## Stage 3 — Plan

Follow `/ticket` Stage 2 using the local ticket (or active slice) as the
`IntakeContract`:

1. In T3 Code, launch top-level **`<slug> Plan`** thread in the workspace shell
   project (`t3_thread_launch`, `notifyOnCompletion: true`, added to the
   proposal's T3 group) following `.agents/agents/planner.md` → writes
   `docs/plans/<slug>.md`. Outside T3, dispatch `planner` directly.
2. Resolve `FLAG: blocking-questions` with the user and resume the **same Plan
   thread** via `t3_thread_send`.
3. **GATE:** present the **Plan Rundown** (per `docs/T3-ORCHESTRATION.md`:
   TL;DR, Plan thread link, Simplest Route, Seams under test, Branching/PR).
   Approve before code.
4. Dispatch `briefing-agent` if `FLAG: context-heavy <repo>`.

## Stage 4 — Build

Follow `/ticket` Stage 3:

- Create/verify inline worktrees via `mise run wt add <repo> <branch>
<start-ref>`.
- In T3 Code, look up/register the canonical repo project in
  `t3_project_list`/`t3_project_create` and launch top-level
  **`<slug> Build · <repo>`** thread(s) via `t3_thread_launch` (`projectId`,
  `workspaceStrategy: { type: "existing_worktree", worktreePath }`,
  `notifyOnCompletion: true`, added to the proposal's T3 group), passing the
  brief and `.agents/agents/<worker>.md` + `.agents/fragments/worker-core.md`.
- Outside T3, use the headless CLI worker path from `/ticket` Stage 3.
- Build test-first (`tdd`) at approved seams, clean up per slice, and pass all
  repo mechanical gates before Stage 5.

## Stage 5 — Simplify → Review

Follow `/ticket` Stage 4:

1. **Simplify:** launch **`<slug> Simplify · <repo>`** thread (`existing_worktree`,
   grouped) in apply + verify + commit mode (or `code-simplifier` outside T3).
2. **Independent review:** run `review-pass --skip-simplifier` across all built
   repos (grouped top-level Review threads in T3, cross-provider on high-risk
   diffs or when requested, Browser thread for UI).
3. **Bounded delta fix loop (max 2 cycles):** send verbatim findings to the
   **existing `<slug> Build · <repo>` thread** via `t3_thread_send`, then send
   the delta (`<prev-head>..<new-head>` + prior findings/dispositions) to the
   **existing Review thread(s)**. Escalate after 2 unresolved cycles.

## Stage 6 — PR & Final Rundown

1. Push from the verified worktree:
   `git -C <worktree> push -u origin <branch>`.
2. Open the PR with `gh pr create` inside `<worktree>` (never call T3's
   `pull_request_create` from the workspace root) using the repo PR template
   filled via the `pr` skill, appending `## Review notes` for non-blocking
   findings. No agent attribution or bot labels.
3. In T3 Code, link every PR to this Orchestrator thread via
   `link_pull_request` / `link_pull_requests`.
4. Present the **Final Proposal Rundown** (per `docs/T3-ORCHESTRATION.md`),
   naming which slice(s) unblock next for multi-slice proposals. STOP; never
   merge.

## Close (`/propose-change close <slug>`)

1. If the workspace has a memory server, save durable repo or cross-repo
   learnings there. Skip this step when none is configured. Never retain
   secrets or routine narration.
2. Write a concise ADR only if a durable, hard-to-reverse decision remains
   unrecorded.
3. Delete `docs/plans/<slug>*` (ticket, slice files, plan, and `-files/`).
4. Remove clean, merged inline worktrees with
   `mise run wt rm <repo> <branch> -y` (ask first if dirty or unmerged).
5. **In T3 Code:** settle every finished thread in the proposal's group via
   `t3_thread_organize` (`action: "settle"`). Only delete a T3 project if a
   disposable fallback project was registered for this proposal (ask before
   `force: true`).
