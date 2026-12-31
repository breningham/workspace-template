---
name: ce-simplify-code
description: "Simplify settled, recently changed code for clarity, reuse, quality, and efficiency while preserving behavior. Use after implementation and before review, not to fix bugs."
argument-hint: "[scope] [--provider <provider>] [--model <model>]"
---

Simplify recently changed code for clarity, reuse, quality, and efficiency while preserving exact behavior. Prioritize readable, explicit code over compact code — fewer lines is not the goal.

## Step 1: Identify scope

Resolve the simplification scope in this order:

1. **User-named scope** is authoritative; do not widen it.
2. **Otherwise, in git**, use the current branch versus its base. Without a usable base, use staged and unstaged changes (`git diff HEAD`).
3. **Outside git or without a diff**, use files the user named or that were edited earlier in the conversation.

If none of the above produces a non-empty scope, stop and ask the user what to simplify rather than guessing. Use the host's blocking question tool already in the current tool list (match by capability, not by a host-specific name). Presence in the current tool list is proof the tool exists; never call a user-facing question tool to discover whether it exists. If a matching tool is listed but unloaded, use the host's tool-discovery primitive to load that capability — do not search for another host's tool name. Fall back to numbered options on the host's user-visible chat surface only when no such tool is in the list or a real question call errors. Never silently skip the question.

**Preflight.** If the scope has no substantive human-authored code — only documentation, generated or vendored files, dependencies or lockfiles, or mechanical churn — report that there is nothing to simplify and stop without reviewers. For mixed scopes, retain only the code. This check is about the kind of change, never its size: explicit small scopes still run, and any size or cost threshold is the caller's to set.

When the platform's task-tracking capability is available, show the review, apply, and verification outcomes without creating one task per reviewer. Otherwise continue without simulating a task list in chat.

## Step 2: Run one fresh review

**Selection.** Accept an optional provider and model in the invocation, as `--provider` / `--model` or natural language. With neither supplied, inherit the current provider, model, and effort settings; do not substitute a preferred tier or a custom agent's configured model. A model alone uses the current provider. For a different provider, resolve its model from an explicit user choice or an exposed configured default; if neither exists, ask which model to use. Announce the resolved selection before dispatch. When an override is supplied, or native dispatch cannot preserve the current settings, read [review-dispatch.md](references/review-dispatch.md).

Dispatch **one generic, report-only subagent** with a fresh context, covering all three lenses below. Use native dispatch for the current provider and settings when supported. Read and pass the **full content** of all three prompt assets as review lenses for this single agent:

- `references/personas/code-reuse-reviewer.md`
- `references/personas/code-quality-reviewer.md`
- `references/personas/efficiency-reviewer.md`

Pass a compact handoff alongside the rubrics:

- Absolute checkout path, branch/base or exact diff, and mutation boundary. For uncommitted work, include staged, unstaged, and relevant untracked files.
- Intended behavior and explicit user-agreed or rejected simplifications, with short reasons. Distinguish these from the implementer's assumptions. Include any caller-passed structure pins.
- Applicable repository instruction paths, relevant callers/tests already located, and existing verification results. Give precise pointers rather than the conversation transcript.

Tell the reviewer to read applicable repository instructions, inspect each changed code file once across the three lenses, and follow callers or dependencies only to substantiate a candidate finding. It must work without further delegation, edits, or running the main thread's verification suite. Request one concise, deduplicated report: category, location, concrete change, and evidence that behavior is preserved; say explicitly when no worthwhile findings remain. Report missing evidence as a limitation, not an invitation to reconstruct the whole project.

Preserve explicit agreements in both review and triage. Reopen one only with new concrete evidence, explaining the conflict rather than silently reversing it. This does not shield the implementer's unapproved choices from review.

Collect the terminal outcome and use the host's supported cleanup for review-owned agents. If native delegation is unavailable and no override was requested, disclose an inline review using the same rubrics. For a failed or unavailable explicit selection, follow the dispatch reference; never silently switch providers or models. Preserve the user's permission settings.

## Step 3: Fix issues

Proceed after the review outcome is complete. Apply worthwhile findings directly; record false positives and low-value findings as skipped with a concrete reason. Reuse the reviewer's evidence and investigate only unresolved claims rather than repeating its whole review.

Inspect beyond the resolved scope when needed to evaluate a finding, but edit only that scope and the import/export lines it needs. For a user-named file or directory scope, those import/export lines must also be inside it; skip any fix that would edit outside the mutation boundary.

Each fix must preserve outputs, errors, side effects, and ordering. If that cannot be established, skip it.

An interface or data shape that existed only in an earlier iteration of the current unshipped scope is not protected behavior once you verify it has no deployed, persisted, public, external, dependent-branch, or in-repo caller outside the resolved scope. Remove that compatibility path only when every required caller update fits the existing mutation boundary; otherwise preserve it.

**Never simplify away a safety check.** Preserve trust-boundary validation, data-loss protection, security checks, and accessibility affordances. Skip any finding that would thin or remove one.

**Honor caller-passed structure pins.** A plan path passed with the structure-pin constraint is context, not scope. Preserve its `session-settled:` Key Technical Decisions, including deliberate duplication or separation.

## Step 4: Verify behavior is preserved

After applying changes, run project-wide typecheck and lint once from the main thread. Run tests matched to blast radius: scoped tests for local changes, broader tests for shared or wide-reach changes, and the full suite when the runner cannot scope tests. If no code changed, report existing check results and any verification gaps without rerunning checks solely for this pass.

Report failures with the check name and relevant output. Fix simplification-caused failures or revert the responsible change; never relax assertions, weaken types, or skip tests.

If no test suite, lint, or typecheck is configured, state that explicitly in the summary; do not silently skip verification.

Finish after verification; do not automatically launch another review. If a follow-up review is requested, pass the previous findings, dispositions, and subsequent diff so it focuses on changes and unresolved issues.

## Step 5: Summarize

Summarize what was already sound and what improved. Report the provider/model used, applied counts by reuse, quality, and efficiency; skipped count with reasons; and check outcomes. If nothing changed, say so. Do not use net lines removed as the success metric.
