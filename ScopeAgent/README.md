# HoldMyScope AI Service — Contract Intelligence Engine

The AI layer behind HoldMyScope. It **reads contracts** and **turns everyday
inputs into amendment proposals**:

- emails, chat messages, voice notes, meeting transcripts, PDFs, Word files, photos and scans
- every finding is tied back to the exact words it came from: page, clause, character offsets, or audio timestamp

It never edits an approved contract. The backend owns users, approvals and versions. This
service proposes, explains and remembers.

| | |
|---|---|
| Swagger UI | `http://localhost:8000/docs` |
| OpenAPI JSON | `http://localhost:8000/openapi.json` |
| Architecture & integration guide (PDF) | [`HoldMyScope_AI_Architecture_and_Integration_Guide.pdf`](HoldMyScope_AI_Architecture_and_Integration_Guide.pdf) |
| Backend integration guide | [`docs/INTEGRATION_GUIDE.md`](docs/INTEGRATION_GUIDE.md) |
| Architecture decisions | [`docs/adr/`](docs/adr/) |
| Real request/response examples | [`docs/examples/`](docs/examples/) |
| Evaluation report | [`reports/eval_report.md`](reports/eval_report.md) |

---

## What it does

**Feature 1 — Contract Analyzer.** `POST /api/v1/contracts/analyze` takes a PDF,
DOCX, scan or text. It returns typed JSON containing:

- parties, contract type, value and currency, dates
- clauses (classified into 20+ categories)
- obligations, deadlines, financial terms and key terms: scope, deliverables, exclusions, payment, penalties, termination, renewal, warranty, disputes, approvals, change management
- risks: ambiguity, missing protections, conflicting clauses, unbalanced terms, unclear payment, inconsistent amounts/dates, and embedded instructions aimed at AI

Every item carries a verbatim quote, page and confidence. No legal advice is given.

**Feature 2 — Input-based Contract Updater.**
`POST /api/v1/contracts/input/process` normalizes any input into one shared
representation. It then sorts each statement into one of these types:

- new information
- clarification
- proposed amendment
- correction
- discussion
- non-contractual

`POST /api/v1/contracts/changes/propose` matches each requested change to the right clause and computes the impact with exact arithmetic:

- money: `Decimal`
- dates: calendar arithmetic
- knock-on edits, e.g. a line-item change moves the contract total

It drafts replacement text in which only the requested values change (validated). It also lists who must approve, quoting the contract's own change-management clause. The backend records the decision; only an **approved** proposal can ever become a new version.

**Also:**

- `POST /api/v1/contracts/query`: evidence-backed answers to questions like "why did the installation price change?" across contract versions, conversations, quotations and amendments.
- `POST /api/v1/contracts/changes/compare`: read-only dry run.
- Async jobs with idempotency keys.

## Quick start (no Docker, no system packages)

Prerequisites:
- [uv](https://docs.astral.sh/uv/) ≥ 0.5
- Python 3.12, pinned in `.python-version`; uv installs it if missing

```bash
cd AI
uv sync                                    # runtime + dev deps (includes a bundled Postgres for dev)
uv sync --all-extras                       # optional: OCR, local speech-to-text, semantic embeddings

export DATABASE_URL=$(uv run python scripts/dev_db.py start)   # local PostgreSQL 16 + pgvector in .local/
uv run alembic upgrade head                # create schemas, tables, immutability triggers

uv run uvicorn app.main:app --reload       # http://localhost:8000/docs
```

Check it:

```bash
curl -s localhost:8000/health   # liveness + which optional integrations are configured
curl -s localhost:8000/ready    # 200 only when DB is reachable, pgvector present, migrations applied
```

Stop the dev database with `uv run python scripts/dev_db.py stop`.

> `scripts/dev_db.py` uses the `pgserver` dev dependency, which ships PostgreSQL
> 16 and pgvector inside the virtualenv. It is for local development only; in
> any deployed environment point `DATABASE_URL` at a managed PostgreSQL with
> the `vector` extension.

### With Docker

```bash
export AI_SERVICE_TOKEN=$(python3 -c "import secrets; print(secrets.token_urlsafe(48))")
docker compose up --build        # db (pgvector/pgvector:pg16) -> migrate -> ai on :8000
```

## Calling the API

The backend calls this service; end users never call it directly. Each request carries:

- a **service token**: `Authorization: Bearer $AI_SERVICE_TOKEN`. Required whenever `APP_ENV` is not `local`/`test`.
- the **trusted context** the backend has already authenticated:
  `X-Tenant-ID`, `X-Workspace-ID`, `X-Actor-User-ID`, `X-Actor-Party-Role` (`customer` | `vendor` | `system`), `X-Permissions`, and an optional `X-Correlation-ID`.

```bash
H=(-H "Authorization: Bearer $AI_SERVICE_TOKEN" -H "X-Tenant-ID: t-1" -H "X-Workspace-ID: ws-1"
   -H "X-Actor-User-ID: u-1" -H "X-Actor-Party-Role: customer"
   -H "X-Permissions: contracts:analyze,contracts:read,contracts:propose_changes,inputs:process,amendments:read,conversations:read,financials:read,jobs:read")

# 1. Analyze version 1 of a contract (text here; PDFs/DOCX go in content_base64)
curl -s localhost:8000/api/v1/contracts/analyze "${H[@]}" -H 'Content-Type: application/json' -d '{
  "contract_id": "ctr-1", "version": {"version_number": 1},
  "document": {"text": "...full contract text...", "filename": "contract.txt"}}'

# 2. Turn a message into an amendment proposal
curl -s localhost:8000/api/v1/contracts/changes/propose "${H[@]}" -H 'Content-Type: application/json' -d '{
  "contract_id": "ctr-1", "source_type": "message",
  "input": {"text": "Please extend the delivery deadline by two weeks because the cabinets are delayed."}}'
```

Full request/response pairs captured from a running service are in [`docs/examples/`](docs/examples/). Every endpoint, permission and error is described in [`docs/INTEGRATION_GUIDE.md`](docs/INTEGRATION_GUIDE.md).

| Endpoint | Purpose | Permission |
|---|---|---|
| `POST /api/v1/contracts/analyze` | Analyze an approved contract version (sync or async) | `contracts:analyze` |
| `POST /api/v1/contracts/input/process` | Normalize and classify any input; index it for retrieval | `inputs:process` |
| `POST /api/v1/contracts/changes/propose` | Create an amendment proposal from an input | `contracts:propose_changes` |
| `POST /api/v1/contracts/changes/compare` | Dry-run comparison, nothing stored | `contracts:read` |
| `POST /api/v1/contracts/changes/{proposal_id}/decision` | Mirror the backend's approval decision | `amendments:record_decision` |
| `POST /api/v1/contracts/query` | Evidence-backed question answering | `contracts:read` (+ domain reads) |
| `GET /api/v1/contracts/{contract_id}/analysis` | Stored analysis (latest or `?version=`) | `contracts:read` |
| `GET /api/v1/contracts/{contract_id}/changes` | Proposals, filter by `?status=` | `amendments:read` |
| `GET /api/v1/jobs/{job_id}` | Background job status and result | `jobs:read` |
| `GET /health`, `GET /ready` | Liveness and readiness | none |

`POST /api/v1/conversation/analyze` and `POST /api/v1/quotations/estimate` are
earlier scaffold placeholders that return stub data. They are not part of the contract engine.

## Configuration

Everything is optional except `DATABASE_URL`. See [`.env.example`](.env.example)
(`cp .env.example .env`; **never commit `.env`**). With no keys at all, the
service runs fully deterministically and makes no external calls.

| Setting | Default | Notes |
|---|---|---|
| `DATABASE_URL` | unset | PostgreSQL 16 + pgvector. Contract endpoints return 503 without it. |
| `AI_SERVICE_TOKEN` | unset | Required outside `local`/`test`. |
| `LLM_PROVIDER` / `LLM_API_KEY` / `LLM_MODEL` | `none` | `anthropic` (default model `claude-sonnet-5-5`) or `openai`. Used only for semantic enrichment; every output is schema- and evidence-validated. |
| `EMBEDDING_PROVIDER` | `hashing` | `fastembed` (local bge-small, `--extra embeddings`) or `openai`. 384 dims. Changing it requires re-indexing. |
| `STT_PROVIDER` | `none` | `faster_whisper` (local, `--extra audio`) or `openai`. |
| `OCR_PROVIDER` | `auto` | RapidOCR (`--extra ocr`), then Tesseract if installed. |
| `JOBS_WORKER_ENABLED` | `true` | In-process worker on the PostgreSQL job queue. |

## Tests and evaluation

```bash
uv run pytest                    # unit + integration + security + eval gates (uses the local dev DB)
uv run pytest -m "not slow"      # skip the real-audio transcription test
uv run python scripts/run_eval.py              # writes reports/eval_report.{json,md}
EMBEDDING_PROVIDER=fastembed uv run python scripts/run_eval.py   # compare semantic embeddings
```

Integration tests use `TEST_DATABASE_URL` if set; otherwise they create a
`holdmyscope_test` database on the local dev server. If no database is available they are skipped.

Current results (deterministic mode, hashing embeddings):

| Metric | Result |
|---|---|
| Extraction accuracy (41 gold checks, 2 contracts) | 100 % |
| False risks on a clean contract | 0 |
| Amendment correctness (18 gold checks) | 100 % |
| Citation quotes verbatim in source | 100 % |
| Numbers in answers not found in evidence | 0 % |
| Retrieval recall@5 / MRR | 91.7 % / 0.878 (fastembed: 100 % / 0.958) |
| p95 latency: analyze / propose / query | ~80 ms / ~30 ms / ~10 ms |

The gold sets are small: two contracts and one voice note, labelled by hand. These numbers
show that the pipeline works end to end. They are **not** accuracy claims for real-world contracts; see "Known limitations".

## Project layout

```
app/
  api/            FastAPI routers, request-context dependency (auth + trusted headers)
  core/           settings, logging, security (permissions, identifiers), error types
  domain/         Pydantic domain models: the typed JSON the API returns
  ingestion/      universal input adapters (text, transcript, PDF, DOCX, image, audio) -> NormalizedDocument
  analysis/       deterministic contract analysis: segmentation, classification, extraction, risk rules
  changes/        intent extraction, clause matching, comparison, amendment drafting
  validation/     evidence verification, draft validation, prompt-injection detection
  retrieval/      indexer, retrieval planner, hybrid (pgvector + full-text) search
  services/       use-case orchestration per endpoint
  orchestration/  PostgreSQL job queue + worker
  persistence/    SQLAlchemy models (7 schemas) and repositories
  providers/      LLM / embeddings / speech-to-text / OCR behind one interface each
migrations/       Alembic (schemas, tables, indexes, immutability triggers)
scripts/          dev_db.py, run_eval.py, capture_examples.py, build_guide_pdf.py
tests/            unit/, integration/, security/, eval/, fixtures/
```

## Known limitations

- **Deterministic first.** Clause classification, extraction and change parsing are rule-based and tuned on English, common-law-style contracts. Unusual layouts, other languages and creative phrasing will lower recall. The LLM path is built and validated by design, but it has **not been run against a live model** in this environment (no API keys were used).
- **Small gold sets.** Evaluation uses two contracts and one voice note. A larger, labelled corpus is the next priority before quoting accuracy.
- **Hashing embeddings** are lexical. Paraphrased questions retrieve better with `EMBEDDING_PROVIDER=fastembed`.
- **Object storage** is a local-filesystem adapter (`storage_key` is resolved under `STORAGE_LOCAL_ROOT`). An S3/GCS adapter is planned.
- **Backend contract is a proposal.** No backend API or event specification was available, so the headers, permissions and decision callback described here are this service's proposed contract. Align them with the backend team before go-live.
- **Docker image** has been validated with `docker compose config` only. It was not built in this environment because no Docker daemon was running.
