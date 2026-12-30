# Agent operating context — workspace shell

> Canonical shared instructions. `GEMINI.md` and
> `.github/copilot-instructions.md` link here; `CLAUDE.md` imports this file
> and adds Claude routing. Edit shared guidance here.

## Repository boundaries and instructions

This is a thin polyrepo management shell, not an application. Each child
repository has its own dependencies and pipelines. There is no top-level
application build, test, or lint. Run commands inside the target repo/worktree.

Before working in a child repo, read its `AGENTS.md`, `CLAUDE.md`, `README.md`,
and `.github/copilot-instructions.md` where present. These take precedence
inside that repo. Every agent, including Claude and Codex, must explicitly
read and follow Copilot instructions if its harness does not load them.
Inspect `.github/instructions/**/*.instructions.md` and apply files whose
`applyTo` patterns match paths relative to the child repo root. Preserve task
scopes such as review-only rules and follow relevant referenced instructions.
Use the checkout or worktree being edited; resolve symlinks without repeatedly
reading the same file.

The workspace root is the directory holding this file. Workspace paths in this
file and in the shared skills and agents (`docs/`, `repos.yaml`, `.agents/`,
`.scripts/`) resolve from it, also in a session started in a child repo.

`repos.yaml` is the catalogue and working set. `checkout: false` means
catalogued but unavailable locally. Follow each repo's own branch model.

## Essential operating rules

- Run scripts through their mapped mise tasks, never `.scripts/` directly.
- Manage inline worktrees with `mise run wt`; never manually edit or delete
  a child repo's `.worktrees/` directory. New worktrees default to `HEAD`;
  specify a start point when needed.
- Change `repos.yaml` entries through `mise run add-repo`, `edit-repo` and
  `rm-repo` instead of yq, which strips the blank lines between entries. Pass
  every value as a flag (`--help` lists them), `--no-clone` to `add-repo` and
  `--keep-files` to `rm-repo`: the user clones (`mise run setup`) and deletes
  checkouts, not the agent.
- Keep cross-project notes in this shell, isolated from production repos.
- For shell changes, read `docs/POLYREPO_CONVENTIONS.md`, work on the default
  branch, and make small coherent commits. Run `mise run check` before
  committing.
- `setup` and `update` continue after individual failures; only their final
  bare "complete" line signals success. Inspect reported failures.
- Removal tasks protect uncommitted, stashed, and unpushed work. Do not bypass
  those protections without authorization.

## Read the relevant reference

Read only what the task needs; repository-local docs take precedence.

| Work                                                                 | Reference                      |
| -------------------------------------------------------------------- | ------------------------------ |
| Shell configuration, scripts, git workflow                           | `docs/POLYREPO_CONVENTIONS.md` |
| T3 Code thread-first orchestration, provider strengths, rundowns     | `docs/T3-ORCHESTRATION.md`     |
| Mise flags, catalogue schema, launchers, toolchain, generated agents | `docs/WORKSPACE-REFERENCE.md`  |
| MCP manifest, guard hooks, workspace memory, skill maintenance       | `docs/WORKSPACE-REFERENCE.md`  |
| MCP and shell gotchas (GitHub CLI, zsh, T3)                          | `docs/WORKSPACE-REFERENCE.md`  |
| Durable workspace and cross-repo decisions                           | `docs/adrs/`                   |

Add a row for each convention doc the workspace writes. The shared agents read
the rows that match their work. Use `mise tasks` and `README.md` for available
workspace commands.

## Code discovery and memory

Prefer codebase-memory-mcp for structural discovery: `search_graph`,
`trace_path`, `get_code_snippet`, then `query_graph` for complex relationships.
Use `get_architecture` for an overview. Fall back to text search (`rg`/`Grep`)
scoped to the target repo directory rather than the polyrepo root (a root
search crosses every checkout and can time out). Index an unindexed repo before
structural discovery. Cross-service HTTP edges are not in the graph; read the
services' API specs for those.

Workspace memory (when the workspace configures a memory server; see
`docs/WORKSPACE-REFERENCE.md`): search it before non-trivial work; after a
notable decision, fix or gotcha, save it. Skip memory steps when none is
configured. Never retain secrets or routine narration.

In T3 Code, multi-stage workflows run through grouped top-level stage threads
bound to the repo's canonical project and `existing_worktree` per
`docs/T3-ORCHESTRATION.md`.

## Agent and skill maintenance

Shared agent bodies live in `.agents/agents/`. Edit those sources, then run
`mise run agents`; do not edit generated Claude/Copilot bodies. Write any
agent-facing text (agents, skills, AGENTS.md) per the `writing-for-agents`
skill. Codex wrappers
live in `.codex/agents/`. Standard shared skills live in `.agents/skills/`;
the ticket source is `.agents/skills/ticket.md`.

MCP servers are declared once in `.agents/mcp.yaml`. Edit the manifest, then
run `mise run mcp`; do not edit `.mcp.json` or `.codex/config.toml`.

Use `/ticket` for ticket work, `/review-prs` for teammates' PRs awaiting your
review, and `code-reviewer` for standalone review. Pass the exact worktree,
branch, base ref, requirements, and verification results. Copilot review is
optional and only runs when explicitly requested.

Use `npx skills find`, `npx skills add`, and `npx skills update` for installed
skills. Install into the affected project by default; global installation
requires an explicit user request. `skills-lock.json` records external skills;
`mise run skills` restores them and links them for Claude. Workspace-owned
skills are tracked instead; `docs/WORKSPACE-REFERENCE.md` lists the ignore
exceptions and the Claude link each one needs. Keep triggers specific to the
work a skill handles.

## Documentation and plans

Put shared conventions in `docs/` and durable architecture/workspace decisions
in `docs/adrs/`. Domain language lives in the workspace `GLOSSARY.md`, when one
exists; setup links it, git-excluded, into every checkout. Use its terms and
edit it here. Keep shared docs grounded and dense, with explicit anti-patterns.
Per-ticket plans belong in git-ignored `docs/plans/<ticket>.md`; individual
scratch specs belong in git-ignored `docs/superpowers/`. Never stage these
directories or store secrets there. Delete a ticket plan when it closes; save
the outcome to workspace memory when one is configured, and any durable shared
decision as an ADR.

## Implementation and commits

- Take the simplest route that meets the objective. Prefer deep modules over
  single-use helpers, avoid speculative abstractions, layers, configuration, and
  failure handling, and surface a required complexity trade-off before building it.
- Before finishing substantive code edits outside `/ticket`, pass repo
  mechanical checks (lint, typecheck, tests) and run a simplification pass
  (`ce-simplify-code`); run `review-pass` before opening a PR.
- Do not add code or test comments unless explicitly asked. Fix code that
  needs a paragraph to justify a workaround.
- Follow the target repo's commit conventions. Never add agent attribution,
  co-author trailers, generated-by footers, or bot labels to commits or PRs.
- Never rewrite history after a branch has landed on any long-lived branch:
  no rebase, squash, amend, or force-push. Merge a newer base into it instead.
- Follow the target repo's PR template, including `.github/PULL_REQUEST_TEMPLATE/`
  variants, when opening a PR.
- Write PR bodies that stay true after the next push or rebase: name the
  tests, files, and checks themselves, and leave tallies of tests, suites,
  files, or lines to the diff and CI.
