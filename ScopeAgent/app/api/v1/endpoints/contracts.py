"""Contract intelligence endpoints."""

from __future__ import annotations

from typing import Annotated, Any

from fastapi import APIRouter, Header, Path, Query, Response, status
from fastapi.responses import JSONResponse

from app.api.deps import Context
from app.domain.changes import ChangeProposalSet, ProposalStatus
from app.domain.contract import ContractAnalysisResult
from app.domain.retrieval import QueryAnswer
from app.orchestration.jobs import JobOutcome, submit
from app.persistence.db import session_scope
from app.schemas.common import ErrorResponse
from app.schemas.contracts import (
    AnalyzeContractRequest,
    CompareChangesRequest,
    CompareChangesResponse,
    DecisionRequest,
    JobAccepted,
    ProcessingMode,
    ProcessInputRequest,
    ProcessInputResponse,
    ProposeChangesRequest,
    QueryRequest,
)
from app.services.analysis import ContractAnalysisService
from app.services.changes import ChangeService
from app.services.inputs import should_run_async
from app.services.query import QueryService

router = APIRouter(prefix="/contracts", tags=["Contract Intelligence"])

IdempotencyKey = Annotated[str | None, Header(max_length=128, description="Repeat-safe key. Same key + same body returns the original outcome; a different body is 409.")]


def _errors(*codes: int) -> dict[int | str, dict[str, Any]]:
    text = {400: "Malformed request", 401: "Service token or trusted context missing/invalid", 403: "Actor lacks a required permission",
            404: "Not found in this tenant/workspace (also returned for resources the actor may not see)",
            409: "Conflict: stale or existing version, invalid status transition, idempotency key reuse",
            415: "Unsupported input format", 422: "Validation or processing failure",
            503: "Required dependency unavailable (database, speech-to-text, OCR)"}
    return {c: {"model": ErrorResponse, "description": text[c]} for c in codes}


def _respond(outcome: JobOutcome, response: Response, ok_status: int = 200) -> Any:
    response.headers["X-Job-ID"] = outcome.job_id
    if outcome.replayed:
        response.headers["Idempotent-Replayed"] = "true"
    if outcome.status != "succeeded":
        url = f"/api/v1/jobs/{outcome.job_id}"
        return JSONResponse(status_code=202, headers={"Location": url, "X-Job-ID": outcome.job_id},
                            content=JobAccepted(job_id=outcome.job_id, status=outcome.status, job_type=outcome.job_type, status_url=url).model_dump())
    response.status_code = ok_status
    return outcome.result


def _async(mode: ProcessingMode, inp) -> bool:  # type: ignore[no-untyped-def]
    return mode is ProcessingMode.ASYNC or (mode is ProcessingMode.AUTO and inp is not None and should_run_async(inp))


ANALYZE_EXAMPLE = {
    "contract_id": "ctr_8812", "title": "Kitchen renovation", "external_ref": "doc_551",
    "version": {"version_number": 1, "backend_version_ref": "ver_1", "effective_date": "2027-01-06"},
    "document": {"storage_key": "tenants/t_1/contracts/ctr_8812/v1.pdf", "filename": "contract.pdf"},
    "processing_mode": "auto",
}


@router.post(
    "/analyze", response_model=ContractAnalysisResult, status_code=200,
    summary="Analyze an approved contract version",
    description=(
        "Parses a contract (PDF, DOCX, scanned PDF/image via OCR, or text) and returns evidence-backed contract "
        "intelligence: parties, clauses, obligations, deadlines, financial terms, risks, ambiguities, missing "
        "information and recommendations. Every finding cites the source text with page and character offsets.\n\n"
        "**Versioning.** The backend calls this for version 1 at upload, and again after an amendment is approved "
        "with `version_number = latest + 1` and the approved `amendment_proposal_id`. Existing versions are immutable "
        "(409); a proposal that is not `approved` can never produce a version (409).\n\n"
        "**Permissions:** `contracts:analyze`.\n\n**Async:** `processing_mode=auto` queues scans and large files and returns `202` "
        "with a job id; poll `GET /api/v1/jobs/{job_id}`.\n\nNot legal advice."
    ),
    responses={202: {"model": JobAccepted, "description": "Queued; poll the job."}, **_errors(401, 403, 404, 409, 415, 422, 503)},
    openapi_extra={"requestBody": {"content": {"application/json": {"example": ANALYZE_EXAMPLE}}}},
)
def analyze_contract(req: AnalyzeContractRequest, ctx: Context, response: Response, idempotency_key: IdempotencyKey = None) -> Any:
    return _respond(submit(ctx, "contract_analysis", req, idempotency_key, _async(req.processing_mode, req.document)), response)


@router.post(
    "/input/process", response_model=ProcessInputResponse,
    summary="Normalize any input (text, PDF, DOCX, image, audio, transcript)",
    description=(
        "Universal Input Processor. Routes the input to its adapter (PDF text+tables, DOCX, OCR, speech-to-text, "
        "transcript), stores the normalized representation with page numbers / audio timestamps / speakers, and files "
        "it into the right intelligence store: conversations are classified statement by statement (most are *not* "
        "change requests), quotations and invoices are parsed into line items and checked against the contract, other "
        "documents are indexed for retrieval. Nothing here changes a contract.\n\n"
        "**Permissions:** `inputs:process` (+ `contracts:read` when `contract_id` is given).\n\n"
        "`visibility=private` + `owner_party_role` keeps an input hidden from the other party."
    ),
    responses={202: {"model": JobAccepted}, **_errors(401, 403, 404, 409, 415, 422, 503)},
)
def process_input(req: ProcessInputRequest, ctx: Context, response: Response, idempotency_key: IdempotencyKey = None) -> Any:
    return _respond(submit(ctx, "input_processing", req, idempotency_key, _async(req.processing_mode, req.input)), response)


@router.post(
    "/changes/propose", response_model=ChangeProposalSet, status_code=201,
    summary="Generate an amendment proposal from an input",
    description=(
        "Contract Updater. Extracts change requests from a message, voice note, transcript or document, matches them "
        "to clauses of the **latest approved version**, compares old vs new (deterministic arithmetic for amounts, "
        "dates and percentages), drafts proposed clause text, validates it, and lists who must approve.\n\n"
        "The result is a **proposal** (`status: proposed`). The contract is never modified. The backend creates a "
        "pending amendment, runs approvals, reports decisions via `POST /changes/{proposal_id}/decision`, and after "
        "approval creates the next version via `POST /contracts/analyze`.\n\n"
        "Supply `input` inline or the `source_id` of an input already processed. A stale `base_version_number` is 409.\n\n"
        "**Permissions:** `contracts:propose_changes` + `contracts:read`. Quotation evidence is used only with `financials:read`."
    ),
    responses={202: {"model": JobAccepted}, **_errors(401, 403, 404, 409, 415, 422, 503)},
)
def propose_changes(req: ProposeChangesRequest, ctx: Context, response: Response, idempotency_key: IdempotencyKey = None) -> Any:
    run_async = _async(req.processing_mode, req.input) if req.input else req.processing_mode is ProcessingMode.ASYNC
    return _respond(submit(ctx, "change_proposal", req, idempotency_key, run_async), response, ok_status=201)


@router.post(
    "/changes/compare", response_model=CompareChangesResponse,
    summary="Dry-run comparison of requested changes against the contract",
    description="Same comparison as `propose`, from free text or explicit structured changes, but nothing is stored. "
                "Use it to preview impact before a user submits.\n\n**Permissions:** `contracts:read`.",
    responses=_errors(401, 403, 404, 409, 422),
)
def compare_changes(req: CompareChangesRequest, ctx: Context) -> CompareChangesResponse:
    with session_scope() as s:
        return ChangeService(s).compare(ctx, req)


@router.post(
    "/changes/{proposal_id}/decision", response_model=ChangeProposalSet,
    summary="Record the backend's approval decision for a proposal",
    description="The backend owns approvals; this mirrors its decision for retrieval and audit (append-only event log). "
                "Terminal states (approved, rejected, withdrawn, superseded) cannot change; a rejected proposal can never "
                "become contract terms.\n\n**Permissions:** `amendments:record_decision`.",
    responses=_errors(401, 403, 404, 409, 422),
)
def record_decision(proposal_id: Annotated[str, Path()], req: DecisionRequest, ctx: Context) -> ChangeProposalSet:
    with session_scope() as s:
        return ChangeService(s).decide(ctx, proposal_id, req)


@router.post(
    "/query", response_model=QueryAnswer,
    summary="Ask an evidence-backed question about the contractual record",
    description="Plans which data domains the question needs (contract, conversations, financials, amendments), "
                "intersects them with the actor's permissions, establishes facts from known relationships, runs hybrid "
                "(vector + full-text) search for discovery, and answers with validated citations.\n\n**Permissions:** "
                "`contracts:read`; each extra domain needs its own read permission or it is skipped (`plan.denied_domains`).",
    responses=_errors(401, 403, 404, 422),
)
def query_contract(req: QueryRequest, ctx: Context) -> QueryAnswer:
    with session_scope() as s:
        return QueryService(s).answer(ctx, req.contract_id, req.question, req.max_evidence_per_domain)


@router.get(
    "/{contract_id}/analysis", response_model=ContractAnalysisResult,
    summary="Get the stored analysis of a contract version",
    description="Latest approved version by default, or `?version=N`.\n\n**Permissions:** `contracts:read`.",
    responses=_errors(401, 403, 404),
)
def get_analysis(contract_id: str, ctx: Context, version: Annotated[int | None, Query(ge=1)] = None) -> ContractAnalysisResult:
    with session_scope() as s:
        return ContractAnalysisService(s).get_analysis(ctx, contract_id, version)


@router.get(
    "/{contract_id}/changes", response_model=list[ChangeProposalSet],
    summary="List amendment proposals for a contract",
    description="Newest first, optionally filtered by status.\n\n**Permissions:** `amendments:read`.",
    responses=_errors(401, 403, 404),
)
def list_changes(contract_id: str, ctx: Context, status_: Annotated[ProposalStatus | None, Query(alias="status")] = None) -> list[ChangeProposalSet]:
    with session_scope() as s:
        return ChangeService(s).list(ctx, contract_id, status_.value if status_ else None)


_ = status
