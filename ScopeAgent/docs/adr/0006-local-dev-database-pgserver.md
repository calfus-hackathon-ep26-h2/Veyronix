# ADR 0006 — Local development database via pgserver

**Status:** accepted · **Date:** 2026-12-04

## Context
Developers need PostgreSQL + pgvector without Docker and without changing system packages. Installing pgvector into a system PostgreSQL requires elevated changes; it was deliberately not done on the development machine.

## Decision
Use the `pgserver` dev dependency. It bundles PostgreSQL 16 and pgvector inside the virtualenv. `scripts/dev_db.py start|url|stop|create-db` manages a data directory under `.local/` (git-ignored). Tests create their own `holdmyscope_test` database there, or use `TEST_DATABASE_URL`. `docker-compose.yml` provides the production-like alternative (`pgvector/pgvector:pg16`).

## Consequences
- `uv sync` is all a developer needs.
- pgserver is never used in deployed environments.
