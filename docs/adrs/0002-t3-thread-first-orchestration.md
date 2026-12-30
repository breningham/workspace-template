# 0002: T3 Code thread-first orchestration

Status: Accepted
Date: 2026-12-27

## Context

A multi-stage workflow (plan, build, simplify, review, pull request) can run
inline in one session or through hidden subagents. Both hide the work. One
long session mixes every stage into one transcript and one diff. A hidden
subagent shows no progress, does not survive a T3 server restart, and loses
its context when a provider reaches a usage limit. T3 Code also rejects
`target.projectId` on a local `delegate_task` call
(`A local task runs in this thread's project`), so a subagent cannot be
pointed at a child repository that way.

A top-level T3 thread bound to a child repository's project and worktree gets
that repository's own instructions, tools and diff view. It stays inspectable
after it finishes, and a later message can reuse it with its context intact.

## Decision

- Run multi-stage workflows (`/ticket`, `/propose-change`, `/review-prs`,
  `/review-pass`, `/babysit-pr`) through an **Orchestrator thread** that
  launches **top-level T3 stage threads** via `t3_thread_launch` and collects
  them in one `t3_thread_group` per ticket, proposal, or review batch.
- Bind repo-scoped threads to the canonical repo's T3 project with
  `workspaceStrategy: { type: "existing_worktree", worktreePath }` after
  creating the inline worktree via `mise run wt add`. Reuse those stage
  threads across amendments, fix cycles, and delta re-reviews via
  `t3_thread_send`.
- Keep all operational details (grouping, wait/wake rules, provider routing,
  quota handling, rundown format, and CLI fallback) in
  `docs/T3-ORCHESTRATION.md`.
- Keep standalone CLI launchers (`mise run claude`, `codex`, `copilot`) and
  native subagents as the fallback outside T3 Code.

## Consequences

- Every major stage (Plan, Build, Simplify, Review, PR Review) is inspectable
  beside its own diff and survives quota resets or direct user replies.
- Repo-scoped threads resolve the repository's own instructions and its
  symlinked skills/MCPs without launching headless CLI processes or creating
  disposable per-ticket T3 projects.
- The Orchestrator thread stays clean and focused on intake, human gates, PR
  linking, and scannable rundowns.
- Dual reviews pair distinct providers (default Claude Opus + Codex) when both
  are available, reducing single-model blind spots.
