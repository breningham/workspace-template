# Workspace tooling reference

Read the relevant section when maintaining workspace tooling, agent definitions,
skills, MCP servers, or memory. Daily operating rules live in `AGENTS.md`.

## How the tooling fits together

Everything is driven by **`repos.yaml`** (the source of truth) through **mise
tasks** that wrap the scripts in `.scripts/`.

- `repos.yaml` declares every repo, how to obtain it, and per-repo `setup_commands`.
- `mise.toml` pins the toolchain and exposes the workspace tasks.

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

Flags the table leaves out: `mise run add-repo`, `edit-repo` and `rm-repo`
prompt (with gum) only for values not passed as flags, and never without a
terminal; `mise run graph refresh` is an alias for `build`, which is
incremental and backfills repos cloned before indexing existed.

`mise run check` validates this shell — `repos.yaml` schema, bash and fish
script syntax and ShellCheck, stale generated definitions and MCP configs,
formatting, docs referencing tasks that exist, instruction symlinks, installed
skills and their metadata, required binaries. Run it before committing changes
to the shell; errors fail it, warnings do not. The `.githooks/pre-commit` hook
and CI run it too.

`mise run setup` and `mise run update` keep going when one repo fails, then
end with a list of what failed and a non-zero exit status — treat a bare
"complete" line as the only success signal.

`mise run rm-repo` and `mise run wt rm` refuse to delete a checkout holding
uncommitted, stashed, or unpushed work unless given `--force`, and require
`--yes` when there is no terminal to confirm on — which is every agent session.

`mise run wt sweep [repo]` removes the worktrees that are finished: no open
pull request on the branch, a clean tree, and `HEAD` contained in a merged or
closed pull request. It prints a `remove` or `keep` verdict for every worktree
before it asks, so running it without `--yes` in an agent session is the dry
run. `mise run disk` reports the size of each checkout, its worktrees and the
tool caches; `--prune` runs the caches' own cleanup commands first.

Tasks carry [`usage`](https://usage.jdx.dev) specs, so mise completes their
arguments in zsh/fish — repo names for `rm-repo`/`edit-repo`/`wt`, tags for
`setup`/`update`. Enable once per shell:
`mise completion zsh > ~/.config/zsh/completions/_mise` (or
`mise completion fish > ~/.config/fish/completions/mise.fish`). The `usage`
CLI (pinned in `mise.toml`) powers it.

Note: a `usage` spec makes mise parse args into `usage_*` env vars instead of
forwarding `$@`, so `setup`/`update`/`wt` read `usage_*` (with a `$@` fallback
for direct calls) and `add-repo`/`edit-repo`/`rm-repo` read only `usage_*`.
yq drops blank lines when it rewrites a file, so `.scripts/repo.fish` puts
back the ones between entries after every write. `graph` has **no** spec so
its subcommand passthrough survives.

### Toolchain

The toolchain is pinned in the tracked `mise.lock`: `mise.toml` says `latest`,
the lock says which version that resolved to, and `mise install` follows the
lock. Bump it deliberately with `mise run upgrade`, which runs `mise upgrade`
and commits the refreshed `mise.lock`, plus the `.mise/locks/` sidecars when
the workspace has pipx tools. `minimum_release_age` keeps a release from
installing in its first six hours; the agent CLIs and `github:` release assets
are excluded.

`mise install` also runs the `postinstall` hook, which sets
`core.hooksPath` to `.githooks` and restores the locked skills. fish, jq,
ShellCheck and the GitHub CLI are installed outside mise.

### Launchers

`mise run claude <repo> --worktree <branch> [--start-point <ref>]` and the
equivalent `mise run codex` and `mise run copilot` commands create or reuse
the inline worktree before starting the agent there. New branches start at
`HEAD`. Put `--` before agent-specific arguments when they include a native
`--worktree` flag. The launchers export `WORKSPACE_AGENT_HARNESS` and
`WORKSPACE_AGENT_ID` (`<harness>:<repo>:<branch>`) so hooks and skills can
identify the running agent.

The Claude launcher also passes the `--agent`'s own `model:`/`effort:` front
matter as CLI flags and disables commit attribution.
`mise run claude <repo> -- -p --agent service-worker …` remains available for
CLI-based worker sessions. T3 Code sessions already opened in the target
project implement there directly; `/ticket` does not relaunch them through
the CLI. Intentional review or cross-provider delegation uses the host's
supported subagent tools, with the target checkout and instructions supplied.

The Codex launcher passes the MCP servers in `.codex/config.toml` to the CLI
as configuration overrides. The Copilot launcher loads the workspace as a
plugin and drops the `github` MCP entry, because Copilot CLI has its own.

### Claude sessions in child checkouts

Any Claude session started under the workspace tree, launcher or not, gets the
workspace context without injection:

- Claude walks up from the session's directory and loads the workspace
  `CLAUDE.md`/`AGENTS.md`. Setting the user-level `cc-plugin-agents-md@builtin`
  `instructionFiles` option to `claude-md-and-agents-md` makes it load the
  child repo's `AGENTS.md` too; under the default, a `CLAUDE.md` higher up
  silently replaces it.
- The `link workspace subagents and skills` global setup command symlinks
  `.claude/agents/*.md`, `.claude/skills/*` and `.mcp.json` into every checkout
  and inline worktree, excluded from git, and approves the linked MCP servers
  in the checkout's `.claude/settings.local.json`. A file the child repo
  tracks under the same name is never replaced.
- The `link domain glossary` global setup command links the workspace
  `GLOSSARY.md`, when one exists, the same way.
- The workspace `.claude/settings.json` only applies to sessions rooted at the
  workspace. Put the empty `attribution` setting and the
  `block-attribution.sh` hook in `~/.claude/settings.json` to cover sessions
  rooted in a child repo.

A session rooted outside the tree (`~/.t3/worktrees/`, `/tmp`) cannot rely on
these ancestor files or setup-created symlinks; verify its instructions and
tools explicitly. In T3 Code, multi-stage workflows run through grouped
top-level threads bound to the canonical repo project with `existing_worktree`
per `docs/T3-ORCHESTRATION.md` (no disposable ticket projects or mandatory CLI
launchers).

### `repos.yaml` entry schema

`repos.yaml` is both the catalogue and the working set: an entry with
`checkout: false` is described for discovery but never cloned, so dropping a
checkout from disk never costs you what you knew about it.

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
for checkouts and worktrees that already existed on disk when the block was
added. It indexes the repo and links the workspace's Claude subagents, skills,
MCP configs and `GLOSSARY.md` (when one exists) into it, git-excluded. Each
entry is a bare command or an `{alias, command}` pair, and each command stays
on one line. Write a long command as a `|-` block, which the catalogue tasks
do not fold. `YAML_FILE` holds the absolute path of `repos.yaml`.

Every repository has one canonical checkout at `<name>/`. Local concurrent work
uses linked worktrees under `<name>/.worktrees/<branch>/`; this state never
belongs in `repos.yaml`. Use `mise run wt add <repo> <branch> [start-point]` for
a new branch; the start point is optional and defaults to `HEAD`. Agent CLIs can
combine creation and launch through the `--worktree` option described above.

## Agent fleet

The workspace's subagents are defined once and shared across harnesses:

- `.agents/agents/<name>.md` — the canonical, harness-neutral agent bodies
  (ROSES structure: Role / Objective / Scenario / Expected Solution / Steps /
  Boundaries). **Edit these.**
- `.claude/agents/<name>.md` — Claude Code wrappers: frontmatter (tools, model,
  permissions) plus the shared body inlined between include markers. Generated
  output — after editing a shared body run `mise run agents`; never edit between
  the markers (Claude Code does not expand `@path` imports in agent files).
- `.github/agents/<name>.agent.md` — GitHub Copilot wrappers: Copilot tool aliases
  plus the same inlined shared bodies, loaded through the workspace plugin
  (`.github/plugin/plugin.json`). Generated output — edit the shared body and
  run `mise run agents`.
- `.codex/agents/<name>.toml` — Codex wrappers: model/sandbox config whose
  `developer_instructions` read the shared body at runtime. `.codex/config.toml`
  wires Codex's MCP servers and is generated from `.agents/mcp.yaml`.
- `.agents/skills/<name>.md` — canonical, harness-neutral skill bodies,
  inlined into `.claude/skills/<name>/SKILL.md` between include markers by the
  same `mise run agents` task. The `/ticket` skill (the default ticket-work
  loop) lives here. Its generated entrypoint is also exposed through
  `.agents/skills/ticket` so harnesses scanning standard skill packages can
  discover it.
- `.agents/skills/<name>/SKILL.md` — standard cross-harness skill packages,
  discovered directly by Codex and symlinked into `.claude/skills/<name>` for
  Claude Code.
- `.agents/fragments/<name>.md` — reusable fragments that the wrappers inline
  after an agent body. `mise run agents` inlines a fragment the same way into
  a `.claude/output-styles/<name>.md` or `.codex/<name>.config.toml` file, when
  the workspace adds one.

The fleet: `planner` (drafts local, git-ignored `docs/plans/<ticket>.md` files;
the /ticket skill orchestrates),
`service-worker` and `frontend-worker` (single-repo implementation, non-UI and
browser UI respectively; both accept a WorkerBrief as their task contract and
share `.agents/fragments/worker-core.md`), `briefing-agent` (compiles a WorkerBrief), `scout` (cheap read-only
recon), `codebase-investigator` (graph-backed structural analysis),
`code-simplifier` (behaviour-preserving simplification; reports by default),
`browser-reviewer` (runs a UI change locally and checks it in a browser;
spawned by `review-pass`), `code-reviewer` (risk
review + merge recommendation; runs verification and MCPs),
`static-code-reviewer` (same rubric from the snapshot only — read and search,
never execute — the Copilot proxy the `pr-review` skill runs alongside
`code-reviewer`). All ten agents have Claude, Codex, and Copilot wrappers
(including `frontend-worker` and `browser-reviewer`). The two reviewers share
`.agents/fragments/review-rubric.md`; edit the rubric there, not in either
agent. For teammates' incoming PR reviews, use `/review-prs`. Claude-specific
routing guidance lives in `CLAUDE.md`.

## MCP servers

MCP configs live in a single canonical manifest, `.agents/mcp.yaml`. Its header
lists the fields a server entry takes. Run `mise run mcp` after editing it to
regenerate `.mcp.json` (Claude Code & Copilot CLI), `.codex/config.toml` (Codex
CLI), `.agents/mcp_config.json` (Antigravity, git-ignored), and the managed MCP
allow/deny permissions in `.claude/settings.json`. Pass `--sync-repos` to also
refresh `enabledMcpjsonServers` across existing child checkouts;
`mise run check` runs the generator in check mode to catch drift. Never edit a
generated file.

The manifest declares three servers: `github`, `codebase-memory-mcp` and
`context7`. The `github` server reads its token from
`GITHUB_PERSONAL_ACCESS_TOKEN` and does not connect without it. Keep secrets
out of the manifest; set them in the git-ignored `mise.local.toml`:

```toml
[env]
GITHUB_PERSONAL_ACCESS_TOKEN = "<token>"
```

To add a server: declare it in `.agents/mcp.yaml`, run `mise run mcp`, and add
its `mcp__<server>` entry to the `tools:` line of each agent wrapper that needs
it (`.claude/agents/<name>.md`, with the matching `"<server>/*"` alias in
`.github/agents/<name>.agent.md`).

Antigravity reads MCP servers only from `~/.gemini/config/mcp_config.json` and
the opened folder's `.agents/mcp_config.json`, and `agy mcp list` shows the
global file only. The `link antigravity mcp config` global setup command
symlinks `.agents/mcp_config.json` into every checkout and inline worktree,
excluded from git. Each stdio server starts through
`.scripts/_antigravity-mcp.sh`, which loads the workspace mise PATH and
`mise.local.toml` secrets, because the Dock app has neither and Antigravity
does not expand `${VAR}`. The generated file holds an absolute path, so it is
per machine and never tracked.

## Claude settings and guard hooks

The tracked `.claude/settings.json` applies to Claude sessions rooted at the
workspace. It sets an empty `attribution`, denies reads of `.env` files,
refreshes the session project's code index after each edit, and holds the MCP
permission entries that `mise run mcp` manages. Three `PreToolUse` hooks in
`.claude/hooks/` inspect each Bash command and deny it with a reason:

| Hook                     | Denies                                                                                                                                                 |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `block-force-push.sh`    | A forced push (`--force`, `--force-with-lease`, `+refspec`, `--mirror`, forced `--all`) to `develop`, `staging`, `master` or `main`.                   |
| `block-attribution.sh`   | A `git commit`/`merge`/`rebase` or `gh pr create`/`edit`/`merge` command that carries a co-author trailer, a generated-by footer or a session trailer. |
| `block-repos-yaml-yq.sh` | An in-place `yq` write to `repos.yaml`. Use `mise run add-repo`, `edit-repo` or `rm-repo`.                                                             |

The hooks need `jq`, and `block-force-push.sh` needs `python3`. The force-push
hook resolves the branch from the command's `-C` path or the session's working
directory, so change into a worktree in its own call before a push that relies
on the current branch.

## Codebase index (codebase-memory-mcp)

A structural graph of the whole workspace is maintained so agents can ask
callers/callees/impact questions across repos.

- **How it's wired:** the `index into codebase-memory-mcp` global setup
  command in `repos.yaml` runs `codebase-memory-mcp cli index_repository` on
  checkout, so a fresh `mise run setup` indexes everything.
  `mise run graph build` backfills/rebuilds existing checkouts.
- **Where it lives:** `codebase-memory-mcp` manages its own index storage.
  Each project is identified by its absolute path. Use `mise run graph status` or
  `codebase-memory-mcp cli list_projects '{}'` to see what's indexed.
- **Keeping it fresh:** run `mise run graph build` after pulling new code, or
  `codebase-memory-mcp cli index_repository '{"repo_path": "<path>"}'` for a single
  repo. Indexing is incremental — only changed files are re-parsed.
- **Querying:** via the `codebase-memory-mcp` MCP server, declared in
  `.agents/mcp.yaml` and generated for every harness via `mise run mcp`.
- **Worktrees:** the global index command runs in the canonical checkout only
  (it tests `IS_PRIMARY_CHECKOUT`), so a linked worktree has no index of its
  own. `mise run wt rm` and `wt sweep` delete an index registered for the
  worktree's path, when one exists.
- **Caveats:** Cross-_service_ edges (HTTP between microservices) are **not** in
  this graph — keep those contracts in your API specs.

## Workspace memory

The workspace ships no memory server. The shared agents and skills treat each
memory step as conditional: they search and save when a memory server is
configured, and skip the step when none is.

To add one:

1. Declare the server in `.agents/mcp.yaml` and run `mise run mcp`. List its
   read tools under `auto_approve_tools` and its destructive tools under
   `disabled_tools`.
2. Add its `mcp__<server>` entry to the `tools:` line of each agent wrapper
   that needs it, then run `mise run agents`.
3. State the reading and saving rules in this section: what to search before
   non-trivial work, where a repo-specific finding goes, where a cross-repo
   finding goes, and how to label a finding's status (planned, on a branch, in
   an open PR, merged or released).

Never retain secrets or routine narration.

## MCP and shell gotchas

Recurring tool failures and the workaround for each.

- **GitHub CLI**: when `mise.local.toml` sets `GITHUB_TOKEN`, `gh` uses it, and
  so do mise's `github:` backends. A PAT there needs `read:org` as well as
  `repo` and `workflow`. Without it `gh pr edit` and GraphQL login lookups fail
  with a scope error; fix the PAT's scopes rather than falling back to a raw
  `gh api` call. Code search is rate-limited to 10 calls a minute: sweep many
  repos through `repos/<r>/contents/...` or `git/trees`, or through local
  checkouts with `mise run each`. `gh run list` has `startedAt`, not
  `runStartedAt`; a rerun keeps its original `createdAt`. Repo secrets are
  write-only: judge them by `updated_at` from `repos/<r>/actions/secrets`, and
  store URLs as variables.
- **Bash tool runs zsh**: a glob with no match aborts the whole command
  (quote it, or `setopt null_glob`); `$ref:file` is parsed as a modifier, write
  `${ref}:file`; `set -- $var` does not word-split, use
  `read -r a b <<<"$var"`; `grep` may be an alias, call `/usr/bin/grep` in
  pipelines. Each `cd` can trigger a permission prompt: use absolute paths and
  `git -C`.
- **T3 `pull_request_create` from shell root**: calling `pull_request_create`
  from the workspace root for a child-repo branch fails because it inspects
  the shell repo. Push with `git -C <worktree> push -u origin <branch>`, create
  with `gh pr create` inside `<worktree>`, and link with `link_pull_request`.
- **Polyrepo-root text searches**: `rg`/`Grep` from the workspace root crosses
  every checkout and can time out; scope searches to target repo directories.

## Skill management

- Use `npx skills find`, `npx skills add`, and `npx skills update` to discover,
  install, and update skills. Do not use tool-specific skill installers such as
  `copilot skill`.
- Install skills into the affected project by default so they are shared by all
  supported agent tooling. Install a skill globally only when the user
  explicitly asks for a global installation.
- Installed skill files land in the git-ignored `.agents/skills/`; the tracked
  `skills-lock.json` is what pins them. `mise run skills` restores anything
  missing and re-links it into `.claude/skills/`, and mise's `postinstall` hook
  runs it, so a fresh clone of this workspace gets the skills with its tools.

### Workspace-owned skills

A workspace-owned skill is tracked in git and absent from `skills-lock.json`,
so external skill restores do not overwrite it. `mise run skills` links locked
skills only, so each owned skill package `.agents/skills/<name>/` needs:

- an exception line in `.gitignore` for its source (`!.agents/skills/<name>/`);
- an exception line in `.gitignore` for its Claude link
  (`!.claude/skills/<name>`);
- an exception line in `.prettierignore` (`!.agents/skills/<name>/`), because
  that file skips the restored third-party skills;
- a tracked symlink `.claude/skills/<name>` that points to
  `../../.agents/skills/<name>`.

A skill written as one harness-neutral body (`.agents/skills/<name>.md`, as
`/ticket` is) needs `.gitignore` exceptions for `.agents/skills/<name>.md` and
`.claude/skills/<name>/`, and a tracked `.claude/skills/<name>/SKILL.md`
wrapper in place of the symlink. `mise run check` warns about a skill that is
neither locked nor tracked.

### Keeping the skill catalog small

- `ce-simplify-code` is workspace-owned, adapted from
  `everyinc/compound-engineering-plugin`, with a tracked Claude symlink.
  It uses one fresh reviewer and accepts a provider/model at invocation;
  omitted choices inherit the current provider/model. Keep it out of
  `skills-lock.json` so external restores preserve this workflow.
- Keep a single active copy of each skill in a harness. Shared workspace
  installations remain available to Claude and other agents even when Codex
  uses the equivalent global or plugin copy.
- For Codex, disable redundant workspace copies in the user's
  `~/.codex/config.toml` with `[[skills.config]]`, an absolute skill path, and
  `enabled = false`. This is a per-machine choice: confirm the retained global
  or plugin skill is installed and enabled first. Do not commit machine paths
  or raise the catalog budget to hide duplication. Re-enable the workspace
  copy if the retained installation is removed. Restart Codex after changes.
- `writing-clearly-and-concisely` is a workspace-owned, tracked skill with a
  narrow trigger, and its Claude symlink is tracked too. It is intentionally
  absent from `skills-lock.json`, so external skill restores do not overwrite
  local guidance. The prose skill is self-contained.
- Run `mise run skills-check` to validate YAML frontmatter and required fields
  and report active duplicate names and catalog characters. It reads workspace
  and global skill entrypoints and local Codex enablement settings. Plugin and
  system skills are additional; use Codex's skill list for the full catalog.
  Counts are diagnostics, not a prediction of tokens or omitted skills.
- The standalone diagnostic exits 1 for validation errors; warnings are
  non-fatal. `mise run check` includes it. Explicit skill
  roots can be supplied for fixture checks: `mise run skills-check -- <root>`.

Codex's [skill documentation](https://learn.chatgpt.com/docs/build-skills)
explains catalog truncation and per-skill enablement. Full skill bodies load
when selected; catalog size concerns metadata, while broad triggers can cause
unnecessary bodies and workflows to load later.
