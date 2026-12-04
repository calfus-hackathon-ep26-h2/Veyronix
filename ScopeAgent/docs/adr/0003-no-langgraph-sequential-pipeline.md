# ADR 0003 — No LangGraph: explicit sequential pipelines

**Status:** accepted · **Date:** 2026-12-04

## Context
LangGraph was suggested "only if justified". The flows here are fixed sequences:
- analysis: normalize → segment → classify → extract → risks → validate
- change: intent → match → compare → draft → validate

None of them loops back on model decisions or needs agent-style branching.

## Decision
Implement each flow as plain, typed Python classes (`ContractAnalyzer`, `ChangePipeline`). Async execution and retries come from the job queue.

## Consequences
- Fewer dependencies; easy to read and unit-test; deterministic.
- Revisit this if a genuinely iterative agent appears, e.g. multi-turn negotiation drafting with tool use.
