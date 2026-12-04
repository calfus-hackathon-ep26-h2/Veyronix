# ADR 0005 — Synchronous SQLAlchemy in FastAPI's threadpool

**Status:** accepted · **Date:** 2026-12-04

## Context
Most request time is CPU-bound parsing (PDF, OCR, regexes), not waiting on I/O. Async database drivers would add complexity without improving latency.

## Decision
Use SQLAlchemy 2.0 with psycopg 3 (sync). Endpoints are plain `def`, so FastAPI runs them in its threadpool. The worker uses the same code paths.

## Consequences
- One code path for the API and the worker; simpler testing.
- Concurrency is bounded by the threadpool and the DB pool size (`DATABASE_POOL_SIZE`); scale with replicas.
