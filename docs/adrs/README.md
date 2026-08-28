# Architecture decision records

This directory contains durable decisions that affect the workspace or more than
one child repository. ADRs explain why a decision was made and what it changes
for future work.

Use an ADR when a settled choice has lasting architectural or workflow
consequences. Keep ticket checklists, implementation sequencing, temporary
research, and unresolved options in the local, git-ignored `docs/plans/` or
`docs/superpowers/` directories.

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
