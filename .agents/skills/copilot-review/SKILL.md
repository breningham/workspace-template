---
name: copilot-review
description: Run an optional local Copilot CLI review on explicit request (not a PR gate).
argument-hint: "<repo> [base-ref]"
disable-model-invocation: true
---

# Local code review with Copilot CLI

Use only when the user explicitly requests it. The ticket workflow uses the
`code-reviewer` agent and does not require an additional Copilot pass.

Do not request or re-request a GitHub Copilot review on the PR itself unless the
user or repository policy explicitly requires it.

## Steps

1. Run the review from the affected child repo, after reading that repo's
   instructions and running its relevant checks.
2. Ensure the `code-reviewer` **skill** (distinct from the workspace's
   code-reviewer agent) is installed in that project. Use
   `npx skills query code-reviewer` to locate it,
   `npx skills add <approved-code-reviewer-source>` to install it, or
   `npx skills update` to refresh an existing installation before reviewing.
3. Give Copilot an exact review scope: the base ref or commit range, any staged
   or unstaged changes to include, the ticket requirements, deliberate design
   decisions, and checks already run. Do not use an ambiguous prompt such as
   `review my changes`.
4. Invoke Copilot non-interactively and explicitly require the skill and a
   read-only, findings-first review:

   ```sh
   copilot -C <repo> --allow-all-tools --deny-tool=write -p \
     'Use the code-reviewer skill. Perform a read-only code review of <exact scope> against <base ref>. Use <requirements and context>. Do not modify files. Report only actionable findings, ordered by severity, with file and line references; say explicitly if there are no findings.'
   ```

5. Treat the output as review input, not proof of correctness: validate each
   finding against the code, address confirmed issues, and rerun relevant
   checks. Surface the local review result to the user; do not post it as a
   Copilot PR review.
