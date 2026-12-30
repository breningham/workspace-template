# Architecture decision records

This directory contains durable decisions that affect the workspace or more than
one child repository. ADRs explain why a decision was made and what it
changes for future work.

Write an ADR only when the choice is all three:

1. **Hard to reverse**: changing your mind later costs real work.
2. **Surprising without context**: a future reader would wonder why, or
   "fix" it back to the obvious path.
3. **A real trade-off**: there were genuine alternatives and you picked one for
   specific reasons.

If any is missing, skip the ADR. Keep ticket checklists, implementation
sequencing, temporary research, and unresolved options in the local,
git-ignored `docs/plans/` or `docs/superpowers/` directories.

Name ADRs `NNNN-short-title.md` and use these sections:

```markdown
# NNNN: Decision title

Status: Proposed | Accepted | Superseded by NNNN
Date: YYYY-MM-DD

## Context

## Decision

## Consequences
```

Never include secrets, personal credentials, or private customer data in an ADR.
