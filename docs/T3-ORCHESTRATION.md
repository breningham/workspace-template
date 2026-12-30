# T3 Code thread-first orchestration

Single source of truth for running multi-stage workflows in T3 Code across the
polyrepo workspace. Skills point here instead of repeating these rules.

## Explicit thread authorization

Invoking `/ticket`, `/propose-change`, `/review-prs`, `/review-pass`, or
`/babysit-pr` authorizes launching top-level T3 threads with `t3_thread_launch`
and organizing them with `t3_thread_group`. Follow this model inside T3 Code
so every stage is visible, resumable, and easy to read beside its own diff.

## Thread topology and grouping

- **Orchestrator thread** (normally rooted in the workspace shell): owns
  intake, grilling, human gates, PR linking, and concise rundowns. It also
  owns the workflow's notes in workspace memory (when the workspace configures
  a memory server; see `docs/WORKSPACE-REFERENCE.md`).
- **One group per workflow run:** call `t3_thread_group` (`action: "group"`)
  with a new UUID, a short topic name (`<TICKET-ID>: <short title>` or
  `PR reviews · <topic>`), and a Lucide `icon` using an unused color. Add
  every launched stage thread to that exact `{ id, name, icon }` object.
- **Stage boundaries get top-level threads:** pass `notifyOnCompletion: true`
  and a deterministic `clientRequestId` to `t3_thread_launch`. Typical group
  size is 3–6 threads: Plan, Build (per repo), Simplify (when substantive),
  Review (per reviewer or per PR), and PR Review (one per PR with
  `reviewPullRequest`).
- **Tiny ephemeral lookups stay inline:** a quick single-file check or symbol
  lookup mid-grill does not warrant its own sidebar thread.
- **Reuse stage threads across iterations with `t3_thread_send`:**
  - plan answers and revisions go back to the Plan thread;
  - review-fix cycles go back to that repo's Build thread (preserving build
    context);
  - delta re-reviews go back to the existing Review thread(s).
- **Lifecycle and settling:** leave active threads unsettled while work is in
  flight. On `/ticket close` or `/propose-change close`, settle every finished
  thread in the group with `t3_thread_organize` (`action: "settle"`). PR
  review threads launched with `reviewPullRequest` settle automatically on
  merge.

## Worktree and T3 project binding

Replace `delegate_task` + `target.projectId` (rejected by T3 for local
projects) with canonical repo projects plus `existing_worktree`:

1. Create or resolve the inline worktree from the workspace root:
   `mise run wt add <repo> <branch> <start-ref>`.
2. Find the canonical repo in `t3_project_list` where `workspaceRoot` equals
   `<workspace-root>/<repo>`. If missing, register it once with
   `t3_project_create` (`title: "<repo>"`, `workspaceRoot:
"<workspace-root>/<repo>"`). Keep canonical repo projects permanently — avoid
   creating disposable per-ticket projects.
3. Launch repo-scoped threads (Build, Simplify, repo-scoped Review) with
   `t3_thread_launch`, passing `projectId: <repo projectId>` and
   `workspaceStrategy: { type: "existing_worktree", worktreePath:
"<abs-worktree-path>" }`. That binds the thread to the repo's diff view,
   its own instructions, and its symlinked skills/MCPs.
4. **Fallback:** if `existing_worktree` is rejected for a repo, launch in the
   workspace shell project (`workspaceStrategy: { type: "root" }`) and pass the
   exact absolute worktree path in the prompt. Never pass `target.projectId`
   to a local `delegate_task`.

## PR creation and linking

Never call T3's `pull_request_create` from the workspace root for a child-repo
branch; it inspects the shell repository and fails. Push with
`git -C <worktree> push -u origin <branch>`, open the PR with `gh pr create`
inside `<worktree>`, and link it to the Orchestrator thread via
`link_pull_request` or `link_pull_requests`.

## Wait and wake discipline

- Always set `notifyOnCompletion: true` on `t3_thread_launch`, then end your
  turn so T3 wakes you reactively when threads finish.
- Read completed threads with `t3_thread_read`. Avoid polling finished or
  non-delegated IDs with `t3_background_wait`.
- If `t3_thread_wait` is ever required, pass `timeoutMs <= 45000` (its hard
  limit).
- Cite every thread in replies using its verbatim T3 `link`
  (`[Title](t3-thread://...)`), never a bare ID or plain title.

## Multi-provider routing and quota resilience

Call `orchestrator_capabilities` once per orchestrator thread to read live
enabled provider and model IDs before launching threads. Route each role to
the strongest enabled provider within quota:

| Role                                                                                     | Preferred provider/model                                                                          |
| ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| Orchestration, cross-repo planning, adversarial plan/code review, architecture docs      | Antigravity (`gemini-pro-orchestrator-neon` / `gemini-4-neon`) or Claude Opus (`claude-opus-5-6`) |
| Implementation (`service-worker`, `frontend-worker`), UI/a11y review, grilling, drafting | Claude (`claude-opus-5-6` / `claude-sonnet-5-6`)                                                  |
| Independent second-opinion review, git/rebase/stack operations, backend/script audits    | Codex (`gpt-6.3-astra` / `gpt-6.2-sol`)                                                           |

- **Cross-provider review rule:** pair two _distinct_ providers for dual
  reviews (default: Claude Opus + Codex at `high` effort/reasoning; substitute
  Antigravity Gemini Neon when requested or when one provider is unavailable).
- **Quota and rate-limit handling:** report the provider quota hit and reset
  time plainly. Keep the stage thread intact so it can resume via
  `t3_thread_send` after reset, or ask the user before switching a
  user-requested model to another provider.

## Orchestrator Rundown format

Shape every stage gate, PR handoff, and catch-up response from an Orchestrator
thread for fast scanning (aligned with `.agents/fragments/adhd-output.md`):

1. **TL;DR:** 1–2 plain-English sentences on what changed and why.
2. **Stage map:** compact table — `Stage | Thread | Provider/Model | Outcome`
   (verbatim T3 link, commit SHA, verdict, or PR URL).
3. **Key decisions & trade-offs:** at most 5 bullets.
4. **Verification & residual risk:** what passed; what did not run or still
   needs attention.
5. **Next action:** one concrete step the user can complete in under 2 minutes.

## Outside T3 Code

In standalone CLI sessions (Claude Code, Codex, Copilot CLI), keep
`mise run claude <repo> --worktree <branch> -- -p --agent <worker>` (or the
equivalent `codex`/`copilot` launcher) and native subagents as the execution
fallback.
