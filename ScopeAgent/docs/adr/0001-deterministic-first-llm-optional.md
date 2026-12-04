# ADR 0001 — Deterministic first, LLM optional and validated

**Status:** accepted · **Date:** 2026-12-04

## Context
Contract figures, dates and approval rules must be exactly right and explainable. Model output can be wrong in ways that look plausible, and the service must work with no API keys at all.

## Decision
- Code, not models, does everything with a right answer:
  - money (`Decimal`) and percentages
  - date arithmetic
  - version rules, permissions and approvals
  - clause numbering and draft validation
- Rules and regexes provide a complete baseline for extraction, classification, risk detection and intent parsing. This is the default `LLM_PROVIDER=none` mode.
- An LLM, when configured, only *adds* semantic findings. Every output is parsed into a Pydantic schema. Quotes must exist verbatim in the source and numbers must appear in the source; anything else is rejected and counted (`quality.llm_findings_rejected`).

## Consequences
- Results are reproducible, testable offline, and free to run.
- Recall on unusual wording is limited until an LLM is enabled. Even with an LLM, the model can never introduce an unsupported fact or approve anything.
