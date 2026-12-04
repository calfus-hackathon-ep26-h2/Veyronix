# ADR 0007 — Immutable contractual records; backend owns approvals

**Status:** accepted · **Date:** 2026-12-04

## Context
The AI must never modify an approved contract, rejected proposals must never become terms, and the full history must survive.

## Decision
- The service proposes and the backend decides. Proposal status here is a **mirror** of the backend's decision, with a fixed transition table; terminal states are final.
- A version after 1 is accepted only with an `approved` proposal based on the current latest version.
- A database trigger (`ops.reject_mutation`) blocks `UPDATE`/`DELETE` on contract versions, analyses, clauses, proposed changes and approval events, and blocks `UPDATE` on source documents and extractions. This holds even if application code is wrong.
- Original files are only ever read, never written.

## Consequences
- History is append-only and auditable. Corrections are new versions or new proposals, never edits.
- Data deletion (e.g. tenant offboarding) needs a privileged maintenance path that disables the trigger. This must be designed with the backend's retention policy.
