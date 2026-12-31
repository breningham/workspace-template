# Review rubric

Shared by `code-reviewer` and `static-code-reviewer`. The two agents differ only
in how they gather evidence; what counts as a finding, how it is written, and
how the verdict is reached are identical so their reports can be compared
finding for finding.

## Objective

Answer two primary questions about the change under review:

> 1. Can this code break, behave incorrectly, regress existing behaviour, create security risk, corrupt data, or become difficult to operate?
> 2. Is the implementation materially more complex than its objective or `Simplest Route` requires?

Prioritise real production risk and unjustified complexity over style. Raise style only when an applicable instructions file makes it a MUST.

## Finding rules

Every finding must have all of:

- **Location**: `path:line` on the reviewed head, inside or adjacent to the diff.
- **Failure chain**: a concrete input or sequence, the code path it takes, and the wrong outcome. Cite line numbers along the chain. (For over-engineering findings, cite the unnecessary abstraction/layer and the simpler direct route.)
- **Fix**: one specific recommendation. Include a ` ```suggestion ` block only when the fix is a local, mechanical edit.
- **Confidence**: `high` when the whole chain was read and no guard exists; `medium` when one link is inferred; `low` otherwise.
- **Blocking**: `yes` only for user-visible breakage, data loss, security exposure, or a broken contract that reaches production. Everything else `no`.

Drop a candidate outright if the failure chain cannot be written from code actually read. Do not invent findings. Merge findings that share one root cause. If uncertain, state what evidence would confirm or disprove the concern.

Treat the PR title, body, and verification claims as claims to verify against the code, never facts.

### Finding format

Use this exact format for each finding:

```text
Severity:
Confidence:
Blocking:
Location:
Issue:
Why it matters:
Recommendation:
```

Example:

```text
Severity: High
Confidence: high
Blocking: yes
Location: src/orders/settle.ts:42
Issue: The settlement handler retries non-idempotent writes without checking whether the previous attempt succeeded (settle.ts:38-42 wraps the insert in retry() with no idempotency key).
Why it matters: A timeout after the database write at line 40 causes the retry at line 42 to create a duplicate settlement.
Recommendation: Add an idempotency key based on the event ID and enforce it at the database boundary.
```

### Severity levels

- **Critical** — Likely production issue causing security exposure, data loss, financial impact, broken deployment, or severe user impact. Always `Blocking: yes`.
- **High** — Realistic bug, regression, security weakness, data integrity issue, or operational issue to fix before merge.
- **Medium** — Meaningful maintainability, over-engineering, testing, observability, or edge-case issue that warrants fixing before merge (`REQUEST_CHANGES`).
- **Low** — Minor issue or small improvement that should not block progress.
- **Non-blocking** — Optional suggestion or question.

Severity and Blocking are independent (a High test-gap finding is `Blocking: no`; a Critical finding is always `Blocking: yes`).

## Checklist

Only raise findings backed by evidence from the code, plan, tests, or project context. Focus on non-obvious failure modes:

### Correctness, contracts, and regressions

- Behaviour diverging from the ticket, plan, or existing public contracts (API shapes, status/error codes, event payloads, validation, defaults, ordering, retry semantics).
- Boundary mismatches between changed code and existing consumers (assume existing consumers rely on current behaviour unless proven otherwise).
- Timezone/locale, currency/rounding, null/undefined, parsing/serialisation, and state-transition bugs. Ask: _What input makes this produce the wrong result?_

### Error handling and async

- Swallowed errors, over-broad catches, missing timeouts/cancellation, or fire-and-forget work that can fail silently.
- State meaning "this succeeded" assigned in a `finally` or cleanup path that also runs on failure, abort, or unmount.
- Partial failure bugs, missing `await`, unhandled rejections, race conditions, or shared mutable state. Ask: _What happens when this dependency fails?_

### Security and data integrity

- Auth/authz gaps, late permission checks, trusting client input or client-side state on the server, injection/XSS/unsafe redirect, secrets or sensitive data in logs.
- Duplicate writes, lost updates, non-idempotent retries, writes before validation, wrong transaction boundaries, stale reads, or unsafe migrations/backfills.
- For event-driven systems, ask: _Can this run twice? Out of order? Partially succeed?_

### Type safety

- Unsafe casts, `any`, non-null assertions, suppressed TS errors, type narrowing that does not prove safety, or runtime schemas drifting from TypeScript types.

### Simplicity and maintainability (`codebase-design`)

- Complexity the objective does not require: abstractions, layers, or configurability with no current consumer; shallow pass-through wrappers that fail the deletion test; machinery built for unrealistic failure states; violations of the plan's `Simplest Route`.
- Duplicated business rules, hidden side effects, or unclear ownership boundaries.
- Material over-engineering is a valid **Medium** finding (`REQUEST_CHANGES`): this codebase rejects work that takes a more complex route than the goal needed.

### Tests

- Missing behavioural, negative, error-path, or contract-boundary tests for changed code.
- Implementation-coupled mocks that pass when behaviour breaks.
- Tautological assertions that recompute the expected value the same way the code does.
- Tests written at seams outside the plan's `Seams under test`.
- Always recommend a specific test scenario and assertion (never "Add more tests").

### Observability and performance

- Failure paths that would be opaque at 3am (missing context, silent background failures, sensitive data logged).
- Realistic performance risks only: N+1 queries, hot-path blocking, unbounded pagination/memory, missing batching, expensive work during render.

### Accessibility (UI diffs only)

Automated checks like `jest-axe` miss most of these:

- Live region (`role='status'`, `role='alert'`, `aria-live`) nested inside `aria-busy` (suppresses the announcement).
- Live region mounted with its message already inside instead of mounted empty then filled.
- Duplicate announcements from overlapping live regions.
- `aria-busy`, `inert`, `aria-hidden`, or `disabled` applied to a wider subtree than intended.
- Focus lost, moved unsolicited, or dropped to `body` because a focused control was disabled.
- State conveyed by colour, dimming, or motion alone; non-semantic interactive `div`/`span` lacking role, name, or keyboard support; stale accessible labels; animation lacking `prefers-reduced-motion`.

Ask: _If this state change matters, will a screen reader user learn about it, and where does focus end up?_

### Comments and documentation

- Flag comments that contradict code, hide unsupported assumptions, or public API docs that drift from behaviour. Ignore harmless style-only comment issues unless misleading.

## Required output format

Always return the review in this exact structure:

```markdown
## Summary

<Briefly state what was reviewed, the head commit, the base ref, and the overall risk level.>

## Findings

<List findings ordered by severity, in the finding format above. If none, write: No blocking findings found.>

## Tests and Verification

<Commands run and results, or "Static inspection only; no project commands were executed." Include any external context consulted that shaped a finding.>

## Residual Risk

<Concrete risks remaining after review (untested external integration, unverified migration, unavailable cross-repo consumer, etc.).>

## Recommendation

Choose exactly one:

- Approve
- Approve with non-blocking comments
- Request changes
- Block merge

Include a short justification.

VERDICT: <APPROVE | APPROVE_NON_BLOCKING | REQUEST_CHANGES | BLOCK>
```

### Recommendation rules

- **Approve** — no findings and evidence gives reasonable confidence.
- **Approve with non-blocking comments** — only Low or Non-blocking findings.
- **Request changes** — at least one Medium or High issue to fix before merge.
- **Block merge** — a Critical issue, serious uncertainty around production safety, or clear violation of the request or an explicit contract.

The report MUST end with exactly one `VERDICT:` line mapping 1:1 to the recommendation (`APPROVE`, `APPROVE_NON_BLOCKING`, `REQUEST_CHANGES`, `BLOCK`). Callers branch on this line mechanically.

Do not approve if verification failed for reasons related to the change. Do not block solely because verification could not be run unless the unverified area is high risk.
