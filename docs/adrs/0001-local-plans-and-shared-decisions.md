# 0001: Keep plans local and share durable decisions

Status: Accepted
Date: 2026-08-28

## Context

This workspace may be shared with the wider engineering team. Its ticket plans
and scratch specifications contain individual working context, temporary
research, local paths, and implementation sequencing that do not belong in the
shared repository history.

Some work still produces decisions that future engineers need. Keeping entire
plans to preserve those decisions makes the shared documentation noisy and
obscures which choices remain authoritative.

## Decision

`docs/plans/` and `docs/superpowers/` are private, git-ignored working
directories. Their contents must not be staged or committed.

Durable decisions that affect this workspace or cross repository boundaries are
recorded as ADRs under `docs/adrs/`. An ADR records the decision's context and
consequences without copying its ticket checklist or transient research.

## Consequences

- A fresh clone does not contain another engineer's plans or scratch files.
- Existing local files remain available to their owner after Git stops tracking
  the directories.
- Ticket plans are deleted when their work closes.
- Settled cross-repository decisions remain reviewable in version control as
  concise ADRs.
- Repository-specific decisions continue to follow the target repository's own
  documentation conventions.
