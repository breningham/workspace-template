---
name: pr-review
description: Benchmark static-code-reviewer and code-reviewer against GitHub Copilot review on a PR or branch (read-only).
argument-hint: "<repo> <pr-number | branch> [--effort lite|standard|deep] [--only static|full] [--no-compare] [--keep-worktree]"
disable-model-invocation: true
---

# Copilot-style PR review, run locally

GitHub's Copilot code review is a closed reviewer: an undisclosed model mix
and prompt, running as an agentic job on the PR head, gathering repository
context by reading and searching only, and holding low-value findings back
into a "Suppressed comments" list. This skill runs the workspace's two
reviewers on the same head, presents each in Copilot's output shape, and
compares all three so the reader can see what static reading finds, what tool
use adds, and where the two disagree.

The review judgement lives in the agents (`.agents/agents/code-reviewer.md`,
`.agents/agents/static-code-reviewer.md`, and their shared rubric
`.agents/fragments/review-rubric.md`). This skill owns only target resolution,
dispatch, rendering, and comparison. Do not review inline.

Read-only. No PR reviews, no PR comments, no tracker comments, no pushes.
Reports go to the scratchpad and the terminal.

## 0. Resolve the target

`<repo>` is a `repos.yaml` name. Derive `<owner>` from the repo's `origin`
remote or its `repos.yaml` URL. `<pr-number | branch>`:

- A number: `gh pr view <n> --repo <owner>/<repo> --json number,title,body,baseRefName,headRefName,headRefOid,files,author,url`.
- A branch: treat it as the head; base is the branch's merge target under the
  repo's branch model (the repo's default branch,
  `git symbolic-ref --short refs/remotes/origin/HEAD`, unless the repo's own
  instructions name another). Look for an open PR for that branch first and,
  if one exists, use it.

`--effort` defaults to `standard`; it sets the inline cap in step 3 and is
reported in the footer. `--only static|full` runs one agent instead of both;
the default runs both.

## 1. Check out the head in a worktree

```sh
mise run wt add <repo> <headRefName>
```

Work only inside `<repo>/.worktrees/<headRefName>`. Fetch first if the branch
is not local. Never review from the primary checkout: it may be on another
branch with local edits. If the worktree already exists, confirm it is clean
and at the PR head before using it, and do not remove it afterwards.

Always review the PR's current head. Never check out an older commit to line
up with an existing Copilot review; a review of stale code is not a review of
the PR.

## 2. Dispatch the reviewers

Run both agents in parallel, in one dispatch, with the same handoff:

- Absolute worktree path, `headRefOid`, `baseRefName`.
- PR title and body, verbatim, labelled as claims to verify.
- The changed-file list.
- Instruction: return the report in the shared rubric's required output
  format, findings in the finding format with Severity, Confidence, Blocking,
  and a line-cited failure chain, ending in the `VERDICT:` line.

`static-code-reviewer` is the Copilot proxy: reading and searching only.
`code-reviewer` runs the project's verification and uses its MCPs. Do not
constrain the full reviewer to make it look like Copilot; the point of running
both is to measure the difference.

Save each raw report to the scratchpad as
`pr-review-<repo>-<pr>-static.md` and `pr-review-<repo>-<pr>-full.md`.

## 3. Render each report in Copilot's shape

For each agent's report, map findings and verdict as follows and write
`pr-review-<repo>-<pr>-<static|full>.copilot.md`. Match the template exactly;
it is what Copilot posts, so the compare step and the reader can line them up.

**Suppression**, mirroring the bot: a finding goes inline only if it is
`Blocking: yes`, or `Confidence: high` and about runtime behaviour. Findings
that are `Confidence: high` but about tests, docs, or stories, and every
`medium` or `low` finding, go to the suppressed list. At `--effort lite` cap
inline at three, keeping the highest severity; at `deep` there is no cap but
the suppression rule still applies.

**Verdict header**, taken from what Copilot actually posts on PRs (never 🔴,
even with several blocking comments):

- 🟡 Changes recommended: at least one inline comment, blocking or not.
- 🟢 Approval recommended: no inline comments, or only minor ones the author
  can take or leave.
- 🔵 Needs a closer look: nothing new to say inline, but a human must still
  decide. Use it when a blocking issue reported on an earlier commit is still
  unresolved, when not every changed file could be reviewed, or when the
  change's blast radius (CI workflows, permissions, CODEOWNERS, auth) warrants
  human sign-off regardless of findings.

The emoji signals how much human attention the PR needs, not the severity of
any single finding; `Blocking: yes|no` carries that per comment. The agent's
`VERDICT:` line is kept in the footer so the two scales can be compared.

```markdown
### 🟢 Approval recommended | 🟡 Changes recommended | 🔵 Needs a closer look

<one sentence: the single most important reason for the verdict>

<details>
<summary>Pull request overview</summary>

<one sentence describing the change>

**Changes:**

- <three to five bullets>

**Review notes:** <blocking issue if any, then the non-blocking themes>
</details>

<details>
<summary>File summaries</summary>

| File   | Reviewed change |
| ------ | --------------- |
| `path` | <one clause>    |

</details>

### Inline comments (n)

**`path:line`**
<failure chain, then fix> Confidence: high|medium|low. Blocking: yes|no.

<details>
<summary>Review details</summary>

### Suppressed comments (n)

**`path:line`**

- <same shape as an inline comment>

* **Files reviewed:** n/n changed files
* **Comments generated:** n
* **Review effort level:** Lite|Standard|Deep
* **Reviewer:** static-code-reviewer | code-reviewer
* **Agent verdict:** <the VERDICT: value>
* **Verification:** <"none (static)" or the commands the full reviewer ran and their results>
* **Model:** <harness and model that produced this report>

</details>
```

## 4. Fetch the real Copilot review

Skip when `--no-compare` or when the target is a branch with no PR.

```sh
.agents/skills/pr-review/scripts/copilot-review.sh <owner>/<repo> <pr>
```

The script prints Copilot's commit. When it is behind the head, say so at the
top of the comparison and treat any Copilot finding the newer commits already
fixed as "addressed since", not as a miss on either side. If there is no
Copilot review, say so and run the static-versus-full comparison alone. Do not
request a Copilot review to get a target.

## 5. Compare

Match findings by file and a line window of ±15, then by root cause when
lines differ. Print after the reports:

```markdown
## Comparison: static vs full vs Copilot <id | none>

**All three (n):** `path:line` — <five-word summary>; static inline|suppressed, full inline|suppressed, Copilot inline|suppressed
**Static and full only (n):** `path:line` — <summary>; static confidence/blocking, full confidence/blocking
**Full only (n):** `path:line` — <summary>; confidence, blocking; <source: verification | MCP context | reading>
**Static only (n):** `path:line` — <summary>; confidence, blocking; <full reviewer's position: disproved by <command> | not raised>
**Copilot only (n):** `path:line` — <summary>; <verdict: missed by both | missed by static only | judged not a finding because ... | out of diff | addressed since>

**Conflicts (n):** `path:line` — <summary>; static says <severity/confidence/blocking>, full says <...>; <which is right and why, citing the evidence that decides it>

**Verdicts:** static <VERDICT>, full <VERDICT>, Copilot <header>
```

"Full only" findings that came from running verification are the expected
value of tool use, not noise; label their source. "Static only" findings are
the interesting ones: either the full reviewer disproved them by execution
(name the command), or it read the same code and did not raise them, in which
case re-read the code and record which reviewer is right. "Conflicts" are the
same location with a different Confidence, Blocking, or severity, or a
different overall verdict; decide each one from the code, not by deferring to
either agent.

For each "Copilot only" item, re-read the code before recording a verdict.
"Missed" is the honest answer when the chain holds.

## Boundaries

- Never post a review, comment, or reaction on the PR.
- Never edit files in the worktree.
- Never review inline; the agents review, this skill renders and compares.
- Remove the worktree only if this skill created it and `--keep-worktree` was
  not passed: `mise run wt rm <repo> <headRefName> -y`.
- Do not request a Copilot review on the PR to get a comparison target; use
  the one that exists or report that there is none.
