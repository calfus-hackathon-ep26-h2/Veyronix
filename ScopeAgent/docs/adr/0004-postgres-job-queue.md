# ADR 0004 — PostgreSQL job queue with in-process workers

**Status:** accepted · **Date:** 2026-12-04

## Context
OCR, transcription and large documents need async processing with retries and idempotency. A broker (Redis, RabbitMQ, SQS) would add infrastructure and a second place where tenant data lives.

## Decision
- An `ops.jobs` table with a unique idempotency key on `(tenant_id, job_type, idempotency_key)` and a stored request hash.
- Workers claim jobs with `SELECT … FOR UPDATE SKIP LOCKED`.
- Failed jobs retry with exponential backoff. Stale `running` jobs are reclaimed.
- A worker thread runs inside each API process (`JOBS_WORKER_ENABLED`). Scaling out means running more replicas, or worker-only replicas.

## Consequences
- Simple, transactional, and observable with SQL.
- Throughput is fine for document workloads, i.e. hundreds of jobs a minute. A broker can replace it behind `orchestration/jobs.py` if needed.
