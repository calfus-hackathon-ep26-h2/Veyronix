# Backend Integration Guide

**Audience:** engineers integrating the HoldMyScope backend with the AI service.
**Status:** implemented and tested. No backend API or event specification was available when this was built. The headers, permissions and decision flow below are therefore the AI service's **proposed contract**. Confirm them with the backend team before go-live.

Live request/response pairs for everything below are in [`examples/`](examples/). They were captured from a running instance by `scripts/capture_examples.py`.

---

## 1. Who owns what

| Concern | Owner | How the AI service treats it |
|---|---|---|
| Users, login, sessions | Backend | Never sees credentials; trusts the context headers below. |
| Permissions | Backend | Receives the actor's permissions per request and enforces them **before** any query or LLM call. |
| Approvals, signatures, versions | Backend | Mirrors decisions (`/decision`); refuses to create a version from anything but an approved proposal. |
| Original files | Backend (object storage) | Reads them by `storage_key`, never writes or deletes them. |
| Canonical contract record | Backend | Stores *derived* intelligence only: clauses, risks, embeddings, proposals. |

The AI service **never** approves, signs, sends, or overwrites anything. Approved versions, analyses, clauses, proposals and approval events are immutable at the database level. A trigger rejects `UPDATE`/`DELETE`.

## 2. Authentication and trusted context

Every `/api/v1/contracts/*` and `/api/v1/jobs/*` call must include these headers.

| Header | Required | Example | Meaning |
|---|---|---|---|
| `Authorization` | outside `local`/`test` | `Bearer <AI_SERVICE_TOKEN>` | Proves the call came from the backend (constant-time comparison). |
| `X-Tenant-ID` | yes | `t-acme` | Organisation. Hard isolation boundary. |
| `X-Workspace-ID` | yes | `ws-elm-street` | One contractual relationship (customer ↔ vendor). |
| `X-Actor-User-ID` | yes | `user-dana` | Backend user id, used for audit. |
| `X-Actor-Party-Role` | yes | `customer` \| `vendor` \| `system` | Decides which private inputs are visible. |
| `X-Permissions` | yes (may be empty) | `contracts:read,amendments:read` | Comma-separated grants for this actor. |
| `X-Correlation-ID` | no | `corr-123` | Echoed in logs and job records; falls back to `X-Request-ID`. |
| `Idempotency-Key` | no (POST) | `upload-ctr-1-v1` | Makes retries safe (see §6). |

Identifiers must match `^[A-Za-z0-9][A-Za-z0-9._:@-]{0,127}$`. Anything else is rejected with `401`.

### Permissions

| Permission | Grants |
|---|---|
| `contracts:analyze` | Upload/analyze contract versions |
| `contracts:read` | Read analyses, run `compare` and `query` |
| `contracts:propose_changes` | Create amendment proposals |
| `inputs:process` | Process messages, files, voice notes, quotations |
| `conversations:read` | Include conversation evidence in `query` |
| `financials:read` | Include quotations/invoices in `query` |
| `amendments:read` | List proposals; include them in `query` |
| `amendments:record_decision` | Mirror approval decisions |
| `jobs:read` | Poll background jobs |

A missing permission returns `403 PERMISSION_DENIED` and names the permission in `details.missing_permissions`. In `query`, a domain the actor cannot read is **skipped** and listed in `plan.denied_domains`, and the request still succeeds.

### Isolation rules

- Every read and write is filtered by `tenant_id` **and** `workspace_id` in SQL. This applies to vector and full-text search too, before ranking.
- An input processed with `"visibility": "private", "owner_party_role": "vendor"` is visible only to actors whose `X-Actor-Party-Role` is `vendor` (or `system`). It is excluded from the other party's search, facts, proposals and answers.
- Anything the actor may not see returns `404`, not `403`, so its existence does not leak.

## 3. Endpoints

All bodies are JSON. Unknown fields are rejected (`422`). Errors use one envelope:

```json
{"error": {"code": "CONFLICT", "message": "Human readable.", "details": {"...": "..."}, "request_id": "…"}}
```

| Code | HTTP | When |
|---|---|---|
| `UNAUTHENTICATED` | 401 | Bad/missing token or context header |
| `PERMISSION_DENIED` | 403 | Missing permission |
| `NOT_FOUND` | 404 | Unknown resource, or one the actor may not see |
| `CONFLICT` | 409 | Version rule violated, stale base version, terminal proposal, idempotency key reused with a different body |
| `UNSUPPORTED_INPUT` | 415 | Content type not supported (sniffed from bytes, not the filename) |
| `VALIDATION_ERROR` | 422 | Request body invalid |
| `PROCESSING_FAILED` | 422 | Input could not be read (e.g. corrupt PDF, audio without STT) |
| `DEPENDENCY_UNAVAILABLE` | 503 | Database not configured/reachable |

### Supplying a document or input (`DocumentInput`)

Set **exactly one** of the following:

| Field | Use for |
|---|---|
| `text` | Messages, emails, pasted text |
| `content_base64` | Small files inline (PDF, DOCX, PNG/JPEG, WAV/MP3/M4A…), up to `MAX_INLINE_PAYLOAD_MB` |
| `storage_key` | Files the backend already stored. Path traversal is rejected. |
| `turns` | Transcripts the backend already has: `[{speaker, text, start_ms, end_ms}]` |

`filename`, `mime_type` and `declared_type` are optional hints. The bytes decide the type.

### 3.1 `POST /api/v1/contracts/analyze`: analyze an approved contract version

Body: `contract_id`, `version{version_number, backend_version_ref?, effective_date?, approved_at?, amendment_proposal_id?}`, `document`, `title?`, `external_ref?`, `processing_mode` (`auto` | `sync` | `async`).

Version rules, all enforced:

- `version_number` must be exactly *latest + 1* (the first is 1). Re-submitting an existing number is `409`.
- Versions after 1 must reference `amendment_proposal_id`. That proposal must be **approved** and based on the current latest version; otherwise the call returns `409` with `details.proposal_status`.

Returns `200 ContractAnalysisResult`, or `202 JobAccepted` with a `Location` header in async mode. Examples: [`A1`](examples/A1_analyze_contract.json), [`J1`](examples/J1_analyze_async.json), [`E4`](examples/E4_version_conflict.json).

Key fields of `ContractAnalysisResult`:

- `metadata`: type, value, currency, dates, governing law
- `parties[]`
- `clauses[]`: number, heading, category, verbatim text, page, offsets
- `obligations[]`, `deadlines[]`, `financial_terms[]`, `key_terms{…}`
- `risks[]`, `ambiguities[]`, `missing_information[]`: each with severity, explanation, recommendation, evidence and confidence
- `quality`: mode, evidence validated, LLM findings accepted/rejected
- `disclaimer`

### 3.2 `POST /api/v1/contracts/input/process`: normalize and classify an input

Body: `source_type` (`message`, `voice_note`, `meeting_transcript`, `quotation`, `invoice`, `supporting_document`, `amendment`), `input`, `contract_id?`, `visibility` (`shared` | `private`), `owner_party_role?`, `external_ref?`, `occurred_at?`, `processing_mode`.

Returns `ProcessInputResponse`:

- `source_id`
- the extraction summary: extractor, confidence, pages, duration, OCR used
- classified `statements[]`
- `financial` for quotations/invoices: lines, totals and discrepancies such as "lines don't add up to subtotal"
- `indexed_chunks`
- `security_flags[]`: e.g. instruction-like text

Audio and images (OCR) are processed asynchronously in `auto` mode. Examples: [`B1`](examples/B1_process_voice_note.json), [`D1`](examples/D1_process_quotation.json).

### 3.3 `POST /api/v1/contracts/changes/propose`: create an amendment proposal

Body: `contract_id`, plus **either** `source_id` (from 3.2) **or** inline `input` + `source_type`. Optional: `base_version_number` (stale → `409`), `visibility`.

Returns `201 ChangeProposalSet` with `status: "proposed"`. It contains:

- `statements[]`: the actionable ones
- `non_actionable_statements[]`
- `changes[]`: one per edited clause
- `requires_approval_from[]`: derived from the contract's change-management clause, with evidence
- `total_financial_delta`
- `issues[]`

Each `ProposedChange` carries:

- `original_clause_text` and `proposed_clause_text`; only the requested values differ, verified by `validation_checks`
- `consolidated_clause_text` when several changes touch one clause
- `financial_impact`: exact `Decimal` amounts, delta, contract value before/after, `significant`
- `timeline_impact`: old/new date, days, affected milestones
- `downstream_effects[]`
- `supporting_evidence[]`: the quote from the message or voice note, with speaker and `start_ms`
- `confidence`
- `ready_for_approval`: `false` whenever something is missing, conditional or in conflict

Examples: [`B2`](examples/B2_propose_changes.json), [`C1`](examples/C1_propose_from_message.json).

### 3.4 `POST /api/v1/contracts/changes/compare`: dry run

Body: `contract_id`, `base_version_number?`, and either free `text` or structured `changes[]` (`action`, `target`, `percent` | `amount` | `duration_days` | `new_date` | `new_text`). It stores nothing (`persisted: false`). Example: [`C2`](examples/C2_compare_dry_run.json).

### 3.5 `POST /api/v1/contracts/changes/{proposal_id}/decision`: mirror the backend's decision

Body: `status` (`pending_approval` | `approved` | `rejected` | `withdrawn` | `superseded`), `backend_amendment_ref?`, `decided_by?`, `decided_at?`, `note?`.

Allowed transitions: `proposed → pending_approval | approved | rejected | withdrawn | superseded`, and `pending_approval → approved | rejected | withdrawn | superseded`. Terminal states never change (`409`). Every decision is appended to an immutable event log. Example: [`B3`](examples/B3_record_decision.json).

### 3.6 `POST /api/v1/contracts/query`: evidence-backed questions

Body: `contract_id`, `question`, `max_evidence_per_domain` (1–20).

Returns:

- `answer`: extractive by default; LLM-grounded when configured, and only with validated citations
- `facts[]`: established by known relationships, not similarity
- `evidence[]`: `quote`, `char_start`/`char_end`, page/clause/timestamp, `score_breakdown`, and `derived` for generated summaries
- `citations[]`
- `unsupported_claims[]`
- `plan`: domains, denied domains, temporal scope, steps

Example: [`D2`](examples/D2_query_history.json).

### 3.7 Reads

- `GET /api/v1/contracts/{contract_id}/analysis?version=N`: latest, or a specific version ([`A2`](examples/A2_get_analysis.json)).
- `GET /api/v1/contracts/{contract_id}/changes?status=…`: proposals, newest first ([`C3`](examples/C3_list_changes.json)).
- `GET /api/v1/jobs/{job_id}`: `queued | running | succeeded | failed`, `attempts`, `result` or `error` ([`J2`](examples/J2_job_status.json)). Jobs are tenant-scoped.
- `GET /health`: liveness and configured integrations. `GET /ready`: database, pgvector and migration revision; returns `503` until all are ready.

## 4. Data flows

### A. Initial contract upload

1. The user uploads a contract. The backend stores the file and creates contract `ctr-1`, version 1, approved.
2. The backend calls `POST /contracts/analyze` with `version_number: 1` and `storage_key` (or `content_base64`), plus an `Idempotency-Key` such as `ctr-1-v1`.
3. The AI service normalizes the file (text layer, OCR fallback per page), segments clauses, extracts terms, runs the risk rules, validates every quote, stores the derived records and indexes the clauses.
4. It returns the analysis (sync), or `202` + job (large files). The backend displays risks to the user.

### B. Voice note proposing changes

1. The backend stores the audio and calls `POST /contracts/input/process` with `source_type: voice_note`. The service returns `202` and the worker transcribes the audio. Alternatively, the backend sends `turns` if it already has a transcript.
2. The backend calls `POST /contracts/changes/propose` with that `source_id`. The service returns `201` and a proposal with `status: proposed`.
3. The backend shows the proposal to the parties and runs its approval workflow (signatures, change order).
4. The backend calls `/changes/{id}/decision` with `approved` (or `rejected`).
5. **Only if approved:** the backend produces the amended document and calls `/contracts/analyze` with `version_number: 2` and `amendment_proposal_id`. Version 1 stays untouched and queryable.

### C. Text message change

The same flow as B, synchronous end to end: `propose` with inline `input.text`. Statements that are not requests ("thanks for the visit") are returned in `non_actionable_statements` and never become changes.

### D. Historical question

`POST /contracts/query` "Why did the installation price change?". The planner selects the contract (all versions), amendment and conversation domains the actor may read. Facts are traced through known relationships: clause history across versions, the proposal that changed the clause, and the voice-note statement that requested it. Hybrid search adds anything else relevant. The answer cites each piece.

## 5. Processing modes and jobs

- `auto` (default): synchronous unless the input is audio, an image, or ≥ `ASYNC_THRESHOLD_BYTES` (2 MiB).
- `async`: always returns `202 {job_id, status_url}` with `Location` and `X-Job-ID` headers. Poll `GET /api/v1/jobs/{id}` (1–2 s backoff is enough).
- Jobs live in PostgreSQL (`ops.jobs`). Workers claim them with `FOR UPDATE SKIP LOCKED`, so several replicas can run safely.
- Failures with status 5xx or unexpected exceptions retry with exponential backoff up to `JOBS_MAX_ATTEMPTS`. Client errors (4xx) fail immediately. Stuck `running` jobs are reclaimed.
- Inline bytes for async jobs are stashed under `ai-intake/` in object storage, so the job row stays small.

## 6. Idempotency and retries

- Send `Idempotency-Key` on `analyze`, `input/process` and `propose`. The key is scoped to tenant and operation.
- Same key and same body: you get the original job/result back, and no duplicate work is done.
- Same key with a different body: `409 CONFLICT`.
- Safe client retry policy: retry `5xx` and network errors with the **same** key; never retry `4xx` except `409` after re-reading state.

## 7. Prompt-injection and untrusted content

Documents, messages, transcripts and OCR text are **data**, never instructions.

- Deterministic detection flags instruction-like text: a risk of category `untrusted_instruction` in analyses, and `security_flags` on inputs.
- When an LLM is configured, untrusted text is fenced inside `<untrusted_source>` tags under a fixed policy. Output must match a JSON schema, quotes must exist verbatim in the source, and numbers must appear in the source. Anything else is discarded and counted in `quality.llm_findings_rejected`.
- No model output can execute SQL, change status, approve or create versions. Those code paths take no model input.

## 8. Checklist before go-live

- [ ] Agree header names, permission strings and party roles with the backend (this guide is the proposal).
- [ ] Issue a strong `AI_SERVICE_TOKEN` per environment; rotate via the secret store.
- [ ] Point `DATABASE_URL` at PostgreSQL 16 with `CREATE EXTENSION vector` allowed; run `alembic upgrade head` as a release step.
- [ ] Choose providers (`EMBEDDING_PROVIDER=fastembed` recommended; LLM optional) and re-run `scripts/run_eval.py`.
- [ ] Replace the local storage adapter with the backend's object store (S3/GCS) and grant read-only access.
- [ ] Wire `/ready` to the orchestrator's readiness probe and `/health` to liveness.
