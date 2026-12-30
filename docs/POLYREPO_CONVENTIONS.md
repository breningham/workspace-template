# Workspace Shell Conventions

Git workflow for **this shell repo only** — the meta-repo that bootstraps and
manages the polyrepo (`repos.yaml`, `mise.toml`, `mise.lock`, `.mise/locks/`,
`.scripts/`, `docs/`, `.agents/`, `.claude/`, `.codex/`, `.githooks/`,
`.mcp.json`, `AGENTS.md`/`CLAUDE.md`, `.gitignore`, `.prettierignore`,
`README.md`). It does **not** apply to any cloned child repo — those are
independent Git repos with their own branching, commit-message, and PR
conventions; follow each repo's own rules there instead.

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

- `repos.yaml` describes one canonical checkout at `<name>/`; it never records
  linked worktrees.
- Run `mise run wt add <repo> <branch> [start-point]` to create a concurrent
  branch. Existing local or remote branches ignore the start point; new branches
  default to `HEAD`.
- Linked worktrees live under `<repo>/.worktrees/<branch>/`. The task adds this
  directory to the clone's local exclude file, so child repositories do not need
  to track a shared ignore rule.
- Before setup, `wt add` clones the canonical checkout's `node_modules`
  directories with APFS copy-on-write (`cp -c`), so a repo whose setup runs
  `npm install` only pays for its differences; `npm ci` deletes the clone.
  Where the clone fails, setup installs the dependencies as usual. It also
  symlinks the repo's `worktree_links` (git-ignored files such as `.env`) from
  the canonical checkout, so edits to them are shared.
  `mise run wt dedupe <repo>` does the same for existing worktrees. `du` and
  `mise run disk` count a clone at full size; `df` shows the real cost.
- Workspace-wide update, open, graph, and each tasks operate on canonical
  checkouts. `mise run status` and `mise run wt list` discover linked worktrees
  from Git rather than `repos.yaml`.
- Start an agent with
  `mise run claude <repo> --worktree <branch> [--start-point <ref>]`, or replace
  `claude` with `codex` or `copilot`. The launcher reuses an existing worktree
  before creating one, and a new branch defaults to `HEAD`.
- The Codex launcher explicitly passes workspace MCP definitions from
  `.codex/config.toml` as CLI configuration overrides, preserving the target
  checkout as its working directory. Direct `codex` launches in child repos
  and app launches do not run this wrapper; do not assume they load the parent
  workspace's MCP configuration.
- Codex stdio credentials use `env_vars` to forward named variables from the
  launch environment. Keep secret values out of tracked configuration. MCP
  configuration discovery and successful server authentication are separate
  checks; `codex mcp list` verifies the former only.
- Remove worktrees through `mise run wt rm`, or `mise run wt sweep` for the
  ones whose pull requests have all merged or closed; never delete their
  directories by hand. `wt rm` and `rm-repo` refuse to delete a checkout
  holding uncommitted, stashed, or unpushed work unless given `--force`, and
  repository removal refuses while linked worktrees exist.
- Tool-managed Claude and Codex worktrees are disposable agent environments,
  not canonical workspace checkouts. Keep branch-owned, long-lived work in the
  inline directory.

## Why

This shell is single-purpose tooling, not a shipped application — the
overhead of feature branches and PRs (which earn their keep in the child
repos, with CI, reviewers, and deploy pipelines) doesn't pay for itself here.
Trunk-based, small commits keep the history a readable record of how the
workspace tooling evolved.
