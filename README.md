# Workspace Meta-Repository Template

A centralized, LLM-friendly workspace manager for polyrepo environments. This
template bootstraps independent Git repositories from a single configuration
file, entirely avoiding the overhead of Git submodules.

It isolates shared documentation and LLM context from production codebases,
drives everything through [mise](https://mise.jdx.dev/) tasks, and maintains a
cross-repo code index for structural code queries across services.

## Prerequisites

- **Git** with SSH access to the repositories you will check out
- **[mise](https://mise.jdx.dev/)** — the task runner; it provisions the rest of
  the toolchain from `mise.toml`, including the code-index CLI

Installed outside mise, for individual tasks:

- **[fish](https://fishshell.com/)** — runs `mise run add-repo`, `edit-repo` and
  `rm-repo`; `mise run check` also requires it
- **[GitHub CLI](https://cli.github.com/)** — repository discovery, the
  `mise run add-repo` defaults and `mise run wt sweep`
- **[jq](https://jqlang.org/)** — the Claude guard hooks, the links into child
  checkouts and worktree removal
- **[Zed](https://zed.dev/)** — the `mise run open` multi-root launcher

## Getting started

1. Click **Use this template** on GitHub (or clone it, do not use `--recursive`).
2. Initialize the new workspace — activates `.gitignore`, resets git history,
   then self-destructs:
   ```bash
   ./init.sh
   ```
3. Trust the toolchain and let mise install it (this also wires the git hooks
   and restores pinned skills):
   ```bash
   mise trust && mise install
   ```
4. Define your projects in `repos.yaml`.
5. Bootstrap the workspace:
   ```bash
   mise run setup
   ```
6. Validate the shell and see the state of every checkout:
   ```bash
   mise run check
   mise run status
   ```

## Everyday commands

Run all workspace commands from this repository's root. Use `mise tasks` to see
the complete list.

| Command                      | Purpose                                                                           |
| ---------------------------- | --------------------------------------------------------------------------------- |
| `mise run status`            | Show each checkout's branch, working-tree state, upstream sync, and index status. |
| `mise run disk`              | Show disk used by each checkout, its worktrees and the tool caches.               |
| `mise run update`            | Fast-forward every checkout without overwriting local work.                       |
| `mise run update -- <tag>`   | Update only repositories with the given tag.                                      |
| `mise run reset <repo>`      | Switch a checkout to its `repos.yaml` branch and fast-forward it.                 |
| `mise run each -- <command>` | Run a command in every checkout, such as `mise run each -- git status -s`.        |
| `mise run open`              | Open all checked-out repositories as a Zed workspace.                             |
| `mise run graph build`       | Incrementally index every checkout in codebase-memory-mcp. `refresh` is an alias. |
| `mise run graph status`      | Show indexed projects and node counts.                                            |
| `mise run skills`            | Restore skills pinned in `skills-lock.json`; add `--force` to reinstall them.     |
| `mise run skills-check`      | Validate skill metadata; report catalog size and duplicate skills.                |
| `mise run agents`            | Regenerate Claude's wrappers from the shared agent and skill definitions.         |
| `mise run mcp`               | Regenerate every harness MCP config from `.agents/mcp.yaml`.                      |
| `mise run claude <repo>`     | Start Claude in a canonical checkout or inline worktree.                          |
| `mise run codex <repo>`      | Start Codex in a canonical checkout or inline worktree.                           |
| `mise run copilot <repo>`    | Start GitHub Copilot in a canonical checkout or inline worktree.                  |
| `mise run format`            | Format the workspace shell with Prettier.                                         |
| `mise run upgrade`           | Run `mise upgrade`, then commit the refreshed `mise.lock`.                        |
| `mise run check`             | Validate this workspace shell before committing changes to it.                    |

`mise run setup` and `mise run update` follow the same failure behaviour: they
finish the remaining repositories, list failures, and exit with a non-zero
status — treat a bare "complete" line as the only success signal.

## Repository catalogue

[`repos.yaml`](repos.yaml) is the source of truth for both repository discovery
and the local working set. Each entry records the Git URL, branch, tags, setup
commands, and a description written to help engineers and agents find the right
repository.

- Entries with `checkout: false` are catalogue records. Setup does not clone or
  index them.
- Repositories are checked out into `<name>/`.
- Additional branches use inline worktrees under `<name>/.worktrees/<branch>/`
  without changing `repos.yaml`.

Add, change or remove repositories through the workspace tasks. Each prompts
for anything not passed as a flag; `--help` lists the flags.

```bash
mise run add-repo --repoUrl git@github.com:your-org/example-service.git
mise run edit-repo --name example-service --branch develop
mise run rm-repo --name example-service
```

Do not edit entries with `yq`: it removes the blank lines between them.

Manage inline worktrees with:

```bash
mise run wt add example-service feature/example
mise run wt rm example-service feature/example
mise run wt list example-service
mise run wt prune example-service
mise run wt sweep example-service
mise run wt dedupe example-service
```

The add command reuses an existing local or remote branch. A new branch starts
at `HEAD` unless a different start point is supplied as the final argument. It
clones each `node_modules` directory from the canonical checkout with a
copy-on-write copy where the filesystem supports one, then links the
git-ignored files that the entry's `worktree_links` field names.

Removal commands protect uncommitted and unpushed work; repository removal also
refuses while linked worktrees exist. Never edit `.worktrees/` manually, and
never run scripts from `.scripts/` directly.

`wt sweep` removes the finished worktrees of one repository, or of every
repository when none is named. A worktree is finished when its branch has no
open pull request, its tree is clean, and its `HEAD` is contained in a merged or
closed pull request. The command lists every worktree as `remove` or `keep` with
the reason, then asks before removing anything. `wt dedupe` replaces the
`node_modules` directories of existing worktrees with clones of the canonical
checkout's.

The agent launchers can create or reuse an inline worktree before starting the
CLI:

```bash
mise run claude example-service --worktree feature/example
mise run codex example-service --worktree feature/example
mise run copilot example-service --worktree feature/example
```

Omit `--worktree` to use the canonical checkout. Arguments after `--` pass
through to the agent CLI.

## Working in a child repository

Before changing a child repository:

1. Change into the repository or worktree directory.
2. Read its `AGENTS.md`, `CLAUDE.md`, and `README.md` when present.
3. Use that repository's package manager, validation commands, branch model, and
   pull request template.

There is no root build, test, or lint command for all repositories. The
workspace shell's `mise run check` validates only the shell configuration and
tooling.

## Agent and architecture context

[`AGENTS.md`](AGENTS.md) contains the canonical workspace instructions, and
[`CLAUDE.md`](CLAUDE.md) imports it and adds Claude routing. Child repository
instructions take precedence inside their directories. Shared agent and skill
definitions live under `.agents/` and generate the harness-specific wrappers
used by Claude Code, Codex, and GitHub Copilot.

The agent fleet has ten agents: `planner`, `service-worker`, `frontend-worker`,
`briefing-agent`, `scout`, `codebase-investigator`, `code-simplifier`,
`code-reviewer`, `static-code-reviewer` and `browser-reviewer`. Five workflow
skills drive them:

- `/ticket` runs a ticket from intake to pull request.
- `/propose-change` does the same for a change that has no ticket.
- `/review-prs` reviews teammates' pull requests that wait on you.
- `/review-pass` reviews your own change before a pull request.
- `/babysit-pr` watches your open pull request through review.

In T3 Code, each skill runs its stages as grouped top-level threads; see
[`docs/T3-ORCHESTRATION.md`](docs/T3-ORCHESTRATION.md).

`codebase-memory-mcp` indexes code structure and supports cross-repository
symbol, caller, callee, and impact searches. mise installs it. The index does
not model HTTP calls between services — keep those contracts in your API specs.

`mise run setup` and `mise run wt add` link the workspace's Claude subagents,
skills and MCP config into each checkout and worktree, and hide the links
through the clone's local exclude file. A session started inside a child
repository, such as a T3 Code thread, then has the same fleet as a session
started with `mise run claude`. A file the child repository tracks under the
same name is never replaced. When the workspace has a `GLOSSARY.md`, setup
links it the same way.

[`.agents/mcp.yaml`](.agents/mcp.yaml) is the one manifest of MCP servers for
all harnesses. `mise run mcp` generates `.mcp.json` (Claude Code and Copilot),
`.codex/config.toml` (Codex), the git-ignored `.agents/mcp_config.json`
(Antigravity) and the managed permission entries in `.claude/settings.json`.
Edit the manifest, never the generated files. The `github` server reads its
token from `GITHUB_PERSONAL_ACCESS_TOKEN`; set that variable in the git-ignored
`mise.local.toml`.

## Shared decisions and local plans

Durable cross-repository decisions belong in tracked architecture decision
records under [`docs/adrs/`](docs/adrs/). ADRs capture why a decision was made
and what follows from it.

Execution plans under `docs/plans/` and scratch specifications under
`docs/superpowers/` are private to the local workspace. Git ignores both
directories. Do not stage or commit their contents, and do not store secrets in
them.

## Reference documentation

- [Workspace conventions](docs/POLYREPO_CONVENTIONS.md) — changes to this shell
- [Workspace reference](docs/WORKSPACE-REFERENCE.md) — tooling, agents, MCP
  servers, guard hooks, memory, and skill maintenance
- [T3 Code orchestration](docs/T3-ORCHESTRATION.md) — thread-first workflows
- [Architecture decisions](docs/adrs/) — durable cross-repository decisions

## Shell completions (zsh / fish)

The tasks ship [`usage`](https://usage.jdx.dev) specs, so mise can complete task
names **and** their arguments — `mise run rm-repo --name <TAB>` lists repo
names, `mise run setup <TAB>` lists tags. The `usage` CLI (pinned in `mise.toml`) powers this;
`mise install` provides it.

Enable mise's completions once per shell:

```bash
# zsh — ensure the dir is on your fpath, then reload
mkdir -p ~/.config/zsh/completions
mise completion zsh > ~/.config/zsh/completions/_mise

# fish
mise completion fish > ~/.config/fish/completions/mise.fish
```

(See `mise completion --help` for bash and other shells.)

## Workspace layout

```text
.
├── repos.yaml          # Repository catalogue and checkout configuration
├── mise.toml           # Pinned tools and workspace tasks
├── AGENTS.md           # Canonical agent instructions
├── CLAUDE.md           # Imports AGENTS.md and adds Claude routing
├── skills-lock.json    # Pins the installed agent skills
├── docs/               # Shared guidance and architecture decision records
│   ├── adrs/           # Tracked architecture decision records
│   ├── plans/          # Local, git-ignored ticket plans
│   └── superpowers/    # Local, git-ignored scratch specifications
├── .agents/            # Shared agent and skill definitions, MCP manifest
├── .claude/            # Claude wrappers, skill links, settings and guard hooks
├── .codex/             # Codex agent wrappers and generated MCP config
├── .mise/              # Lock sidecars, when the workspace pins pipx tools
├── .githooks/          # pre-commit validation, wired by mise's postinstall
├── .scripts/           # Internal task implementations; invoke through mise
└── <repository>/       # Independent, git-ignored child repositories
    └── .worktrees/     # Optional inline branch worktrees
```

The shell tracks only its configuration, scripts, agent definitions (`.agents/`,
`.claude/`, `.codex/`), lock files (`mise.lock`, `.mise/locks/`), shared
documentation, and ADRs. Child repositories, local planning files, restored
skills, local Claude state, and inline worktrees remain git-ignored.
