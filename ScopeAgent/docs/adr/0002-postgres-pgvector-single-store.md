# ADR 0002 — One PostgreSQL with pgvector; logical stores as schemas

**Status:** accepted · **Date:** 2026-12-04

## Context
The spec asks for document, contract, conversation, financial, retrieval and amendment stores with tenant isolation, plus hybrid search. Separate databases (a vector DB, a search engine, a queue) would each need their own tenancy enforcement and backups, and would leave gaps in consistency between them.

## Decision
- One PostgreSQL 16 database with `pgvector`.
- Seven schemas, one per logical store: `documents`, `contract_intel`, `conversation_intel`, `financial_intel`, `retrieval`, `amendment_intel`, `ops`.
- Vector search uses HNSW (cosine). Full-text search uses a generated `tsvector` with a GIN index.
- Both run in the same SQL statement as tenant, workspace, contract, version and visibility filters.
- JSONB only for flexible metadata; facts that are queried are typed columns.
- No Redis: the job queue uses PostgreSQL row locks (ADR 0004), and nothing else needs a cache yet.

## Consequences
- Isolation is enforced once, in SQL, before ranking.
- A single backup covers everything, and transactions span the stores.
- At very large scale the `retrieval.chunks` table may move to a dedicated instance. The schema boundary makes that a configuration change, not a redesign.
