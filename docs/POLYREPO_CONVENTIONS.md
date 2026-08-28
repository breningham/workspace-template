# Workspace Shell Conventions

Git workflow for **this shell repo only** — the meta-repo that bootstraps and
manages the polyrepo (`repos.yaml`, `mise.toml`, `mise.lock`, `.scripts/`,
`docs/`, `.agents/`, `.githooks/`, `.mcp.json`, `.opencode.json`,
`AGENTS.md`/`CLAUDE.md`, `.gitignore`, `README.md`). It does **not** apply to
any cloned child repo — those are independent Git repos with their own
branching, commit-message, and PR conventions; follow each repo's own rules
there instead.

## Workflow

- **Work directly on the default branch.** Workspace-configuration changes
  don't need a feature branch or a PR — there's no CI/build to gate on and no
  other consumers to coordinate with.
- **If you do branch** (e.g. to try something you might discard, or to stage a
  multi-step change before it's ready to land), keep it short-lived: merge it
  back as soon as it's coherent, then delete it. Don't let a workspace branch
  outlive the change it was for.
- **Smallest possible commit.** One logical change per commit — a new mise
  task, a `repos.yaml` entry, a convention doc update — not a batched "update
  several things" commit. Small commits make `git log`/`git blame` on the
  workspace tooling actually useful later.
- Run `mise run check` before committing; the pre-commit hook runs it anyway.

## Git hooks

- `.githooks/pre-commit` runs `mise run check`, so a broken shell (stale
  generated definitions, invalid `repos.yaml`, formatting drift) can't be
  committed. Skip a single commit with `git commit --no-verify`.
- `core.hooksPath` is local git config, so a fresh clone loses it. `mise
install`'s postinstall hook restores it (`git config core.hooksPath
.githooks`); restore manually with the same command if needed.
- Hooks belong to the child repos too — wire those per-repo through the
  `repos.yaml` `setup_commands`, not at the workspace root.

## Documentation visibility

- **Share durable guidance.** Track cross-repo conventions, architecture
  references, and architecture decision records. ADRs live in `docs/adrs/` and
  record a settled decision's context and consequences.
- **Keep working plans local.** `docs/plans/` and `docs/superpowers/` are
  git-ignored private workspaces. Never stage or commit their contents, and
  never store secrets in them.
- **Promote decisions, not plans.** When a ticket produces a durable
  cross-repo decision, write a concise ADR and delete the local plan when the
  ticket closes. Do not preserve ticket checklists as shared documentation.

## Child repository worktrees

- `repos.yaml` describes one canonical checkout per entry at `<name>/`; it
  never records worktree state.
- Concurrent local work uses inline worktrees under `<name>/.worktrees/<branch>/`
  via `mise run wt add <repo> <branch> [start-point]`. Never edit or delete
  that directory manually — `mise run wt rm` and `wt prune` know about the
  linked-checkout bookkeeping.
- `wt rm` and `rm` refuse to delete a checkout holding uncommitted, stashed,
  or unpushed work unless given `--force`.
