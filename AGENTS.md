# Agent operating context — workspace shell

> Canonical agent instructions for this repo. `CLAUDE.md`, `GEMINI.md` and
> `.github/copilot-instructions.md` are symlinks to this file — edit it here.

## What this repo is

This is **not** an application. It's a thin shell that bootstraps and manages a
polyrepo workspace of independent repositories. Each subdirectory is its own Git
repo with its own deps, lint, and deploy pipeline — there is **no top-level
build/test/lint**. Always `cd` into a specific repo before running its commands,
and read that repo's own `CLAUDE.md`/`AGENTS.md`/`README.md` (they take
precedence inside that repo).

The cloned repos are git-ignored; this shell only tracks `repos.yaml`,
`mise.toml`, `mise.lock`, `skills-lock.json`, `.scripts/`, `.agents/`,
`.githooks/`, `docs/`, and the agent instruction symlinks.

## Operational rules

1. **Never** run scripts in `.scripts/` directly — always use the mapped mise task.
2. **Never** edit or delete a child repository's `.worktrees/` directory
   manually — manage inline worktrees with `mise run wt`.
3. Change `repos.yaml` entries through `mise run add-repo`, `edit-repo` and
   `rm-repo`, not `yq`, which strips the blank lines between entries. Pass
   every value as a flag, with `--no-clone` on `add-repo` and `--keep-files` on
   `rm-repo`: the user clones (`mise run setup`) and deletes checkouts.
4. Keep cross-project notes in this shell, isolated from the production repos.
5. Commit changes to this shell directly on the default branch, in the smallest
   coherent commits. Run `mise run check` before committing.

## How the tooling fits together

Everything is driven by **`repos.yaml`** (the source of truth) through **mise
tasks** that wrap the scripts in `.scripts/`.

- `repos.yaml` declares every repo, how to obtain it, and per-repo `setup_commands`.
- `mise.toml` pins the toolchain and exposes the tasks below. Resolved versions
  and checksums are recorded in `mise.lock`, so a fresh clone installs the
  versions this workspace was last verified against.

### mise tasks (run from this directory)

| Task                                            | What it does                                                                                                                                                                 |
| ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mise run setup`                                | Bootstrap every repo in `repos.yaml` (idempotent — skips existing). Append a tag for a subset, e.g. `mise run setup -- backend`.                                             |
| `mise run add-repo --repoUrl <url>`             | Add a repo to `repos.yaml` and clone it. Prompts for each value not passed as a flag (`--help` lists them); `--yes` takes every default, `--no-clone` writes the entry only. |
| `mise run edit-repo --name <name>`              | Change fields of a `repos.yaml` entry. Pass the fields as flags, or pick them at the prompt.                                                                                 |
| `mise run rm-repo --name <name>`                | Remove a repo from `repos.yaml` and delete its checkout (`--keep-files` to drop the entry only; refuses while unpushed/uncommitted work or linked worktrees exist).          |
| `mise run status`                               | One-screen overview: branch, dirty/clean, sync vs upstream, index status, plus drift.                                                                                        |
| `mise run open`                                 | Launch the multi-root workspace in Zed for all cloned repos.                                                                                                                 |
| `mise run wt add <repo> <branch> [start-point]` | Add an inline worktree under `<repo>/.worktrees/<branch>/`. Resolves local → remote → new-off-`HEAD`, then runs that repo's `setup_commands`.                                |
| `mise run wt rm <repo> <branch>`                | Remove a worktree and its local branch (refuses unpushed/uncommitted work unless `--force`).                                                                                 |
| `mise run wt list <repo>` / `wt prune <repo>`   | List or clean up inline worktrees.                                                                                                                                           |
| `mise run wt sweep [repo]` / `wt dedupe <repo>` | `sweep` removes worktrees whose pull request is merged or closed. `dedupe` replaces worktree `node_modules` with clones of the canonical checkout's.                         |
| `mise run claude <repo> [--worktree <branch>]`  | Start Claude in a canonical checkout or inline worktree. Same shape for `codex` and `copilot`. Arguments after `--` pass through to the CLI.                                 |
| `mise run disk`                                 | Show disk used by each checkout, its worktrees and the tool caches (`--prune` runs the caches' cleanup commands).                                                            |
| `mise run update`                               | `git pull --ff-only` every canonical checkout (optional tag filter: `mise run update backend`).                                                                              |
| `mise run reset <repo>`                         | Switch a checkout (or `--all`) to its `repos.yaml` branch and fast-forward it. Skips uncommitted work and deletes no branches.                                               |
| `mise run each -- <cmd>`                        | Run a command in every checked-out repo (e.g. `mise run each -- git status -s`).                                                                                             |
| `mise run graph <build\|refresh\|status>`       | Manage the codebase-memory-mcp index (see below).                                                                                                                            |
| `mise run agents`                               | Re-inline the shared agent/skill bodies into the generated wrappers. `--check` reports drift without writing.                                                                |
| `mise run mcp`                                  | Regenerate every harness MCP config from `.agents/mcp.yaml`. `--check` reports drift without writing; `--sync-repos` also approves the servers in child checkouts.           |
| `mise run skills`                               | Restore the skills recorded in `skills-lock.json` (`--force` reinstalls all).                                                                                                |
| `mise run skills-check`                         | Validate each skill's front matter and report the catalog size and duplicate skills. `mise run check` runs it.                                                               |
| `mise run check`                                | Validate the shell: repos.yaml schema, scripts, generated definitions, formatting, docs, tools.                                                                              |
| `mise run format`                               | `prettier --write .` across the shell repo.                                                                                                                                  |
| `mise run upgrade`                              | Run `mise upgrade`, then commit the refreshed `mise.lock`.                                                                                                                   |

Tasks carry [`usage`](https://usage.jdx.dev) specs, so mise completes their
arguments (repo names, tags) in zsh/fish.

### `repos.yaml` entry schema

| Field            | Notes                                                                                                                          |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `name`           | Local directory name.                                                                                                          |
| `url`            | Remote git URL (SSH or HTTPS).                                                                                                 |
| `branch`         | Branch to track — defaults to `main`.                                                                                          |
| `checkout`       | `false` marks a catalogue-only entry: described for discovery, never cloned or indexed.                                        |
| `tags`           | Grouping labels for `mise run setup -- <tag>`.                                                                                 |
| `setup_commands` | Array run inside the repo after checkout (e.g. `mise use node@24`, `npm i`). `setup_command` (singular string) also supported. |
| `worktree_links` | Git-ignored files (e.g. `.env`) that `mise run wt add` links from the canonical checkout into each new worktree.               |
| `description`    | Multi-line context written for LLMs — keep it useful, not a one-liner.                                                         |

A top-level `global.setup_commands` block runs in every repo and inline
worktree after checkout, before that repo's own `setup_commands` — and also
for checkouts that already existed on disk when the block was added. It
indexes the repo and links the workspace's Claude subagents, skills, MCP config
and `GLOSSARY.md` (when one exists) into it, git-excluded, so a session started
inside a child repo has the same fleet.

There is one canonical checkout per entry. Concurrent local work uses inline
worktrees under `<name>/.worktrees/<branch>/`; that state never belongs in
`repos.yaml`.

## Agent fleet

Subagents are defined once and shared across harnesses:

- `.agents/agents/<name>.md` — the canonical, harness-neutral agent bodies.
  **Edit these.**
- `.agents/skills/<name>.md` — harness-neutral skill bodies, and
  `.agents/skills/<name>/SKILL.md` — standard cross-harness skill packages.
- `.agents/fragments/*.md` — reusable fragments included by the bodies above.
- Generated wrappers (`.claude/agents/`, `.github/agents/`) inline the shared
  bodies between include markers — never edit between the markers. After
  editing a shared body, run `mise run agents`.

The agent launchers export `WORKSPACE_AGENT_HARNESS` and
`WORKSPACE_AGENT_ID` (`<harness>:<repo>:<branch>`) so hooks and skills can
identify the running agent.

## Cross-repo code index (codebase-memory-mcp)

A structural graph of the whole workspace is maintained so agents can ask
caller/callee/impact questions across repos.

- **How it's wired:** the `global.setup_commands` block in `repos.yaml` runs
  `codebase-memory-mcp cli index_repository` on checkout, so a fresh
  `mise run setup` indexes everything. `mise run graph build` backfills or
  incrementally rebuilds existing checkouts.
- **Where it lives:** codebase-memory-mcp manages its own index storage; each
  project is identified by its absolute checkout path. `mise run graph status`
  lists indexed projects and node counts.
- **Querying:** via the `codebase-memory-mcp` MCP server. `.agents/mcp.yaml`
  declares each MCP server once; `mise run mcp` generates the harness configs
  from it. Edit the manifest, never `.mcp.json` or `.codex/config.toml`.
- **Caveats:** cross-service HTTP edges are not in this graph — model those
  where your API specs live.

## Workspace docs (`docs/`)

This shell's own `docs/` directory holds durable, cross-repo guidance —
convention references and architecture decision records (ADRs). Don't confuse
it with any individual repo's own `docs/` — a repo's own docs are scoped to
that repo and take precedence there, same as its `CLAUDE.md`/`AGENTS.md`.

**Writing here:** put cross-cutting conventions and architecture references in
`docs/`. Store durable, shared architecture or workspace decisions in
`docs/adrs/`; an ADR records the context, decision, and consequences rather
than ticket execution steps. Keep shared docs dense and machine-readable, with
grounded statements and explicit anti-patterns rather than prose summaries.

Per-ticket implementation plans live in `docs/plans/`. They are private working
contracts for one engineer, not team documentation: `docs/plans/` is
git-ignored, and plans must never be staged or committed. `docs/superpowers/`
is also git-ignored local scratch space. Never store secrets in either
directory. Delete a plan when its ticket closes; save the durable outcome and
capture any cross-repo decision as an ADR instead of preserving the plan.

## Design principle

**Take the simplest route to the objective.** Design from the goal, not from
the shape of the current implementation. Prefer the approach with the fewest new
concepts (abstractions, layers, config, indirection) that meets the acceptance
criteria. Do not engineer for unrealistic failure states or speculative future
needs. If a requirement genuinely seems to demand complexity, surface that
trade-off before building it.

## Code style

- Do **not** add comments to code or tests unless explicitly asked.
- If you need a paragraph-long comment to justify why a workaround is ok, fix
  the code instead.

## Committing

- Follow conventions set by the project you are working in.
- **Never rewrite history after a merge** — once a branch's commits have landed
  on a long-lived branch, no rebase, no squash, no amend, no force-push.
- Do **not** add yourself as a co-author on the commit or PR body, and do not
  add agent attribution or tagging anywhere on a PR.
- When opening a PR, follow that repo's pull request template if it has one.
