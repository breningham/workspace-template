@AGENTS.md

# Claude Code routing

For ticket work, start with `/ticket <TICKET-ID>`. In T3 Code, this thread
acts as the **Orchestrator thread** and launches grouped top-level stage
threads per `docs/T3-ORCHESTRATION.md`. Outside T3, `/ticket` keeps its
headless CLI worker and native subagent fallback. Dispatch agents directly only
for ad-hoc work outside that loop.

Agent bodies are generated from `.agents/agents/` (shared with Codex and
Copilot). Edit the shared file, then run `mise run agents` to re-inline it
between include markers — never edit between the markers directly.

## Default workflow

For normal ticket work, run `/ticket <TICKET-ID>`:

```text
Orchestrator thread (intake + grill + gates + ADHD-friendly Rundown)
  -> [Plan thread]
  -> [Build thread per repo (canonical project + existing_worktree)]
  -> [Simplify thread per repo]
  -> [Review threads: code-reviewer + cross-provider 2nd reviewer + browser if UI]
       ^_____________ reuse Build & Review threads via t3_thread_send _____________|
  -> push (git -C <wt>) + gh pr create + link_pull_request + Final Rundown
```

- Incoming review requests from teammates: `/review-prs` (one grouped T3
  thread per PR with dual cross-provider reviewers, delta re-reviews, and draft
  replies for the user's approval).
- Your own open PRs: `/babysit-pr <PR>` (watches via `watch_pull_request`,
  runs fixes in a grouped Worker thread after simplify + review, drafts replies
  for approval).
- Ticket-less or side-project changes: `/propose-change "<idea>"` (extra
  grilling + domain modeling + local ticket/slices through PR without a
  tracker ticket).
- Standalone design/plan interviews outside `/ticket`: `/grill-with-docs`
  (runs `grilling` + `domain-modeling`).

## Code quality bar outside `/ticket`

Whenever Claude writes substantive code outside `/ticket`:

- **Small / ad-hoc edits:** pass repo mechanical checks (lint, typecheck, scoped
  tests) and run `/ce-simplify-code` before finishing or committing.
- **Feature branches, PR-bound work, or high-risk changes** (auth/permissions,
  payments, migrations, IAM/infra/deploy workflows, shared packages): run
  `/ce-simplify-code` then `/review-pass --skip-simplifier` (adds a
  cross-provider second reviewer on high-risk diffs in T3 Code).

## Under T3 Code

Follow `docs/T3-ORCHESTRATION.md`:

- Invoking `/ticket`, `/propose-change`, `/review-prs`, `/review-pass`, or
  `/babysit-pr` authorizes launching top-level T3 threads (`t3_thread_launch`
  with `notifyOnCompletion: true`) and grouping them (`t3_thread_group`).
- Bind repo-scoped threads to the canonical repo project with
  `workspaceStrategy: { type: "existing_worktree", worktreePath }` after
  creating the inline worktree via `mise run wt add`. Never pass
  `target.projectId` to a local `delegate_task`.
- Never call T3's `pull_request_create` from the workspace root for a
  child-repo branch; push with `git -C <worktree>`, run `gh pr create` inside
  `<worktree>`, and link via `link_pull_request`.
- Reuse stage threads via `t3_thread_send` for plan amendments, fix cycles, and
  delta re-reviews.
- For context-heavy or portable handoffs, run `briefing-agent` first and pass
  its WorkerBrief to the section's worker in place of a plan section.

Single-repo agents stay scoped to one repo and escalate cross-repo work.
