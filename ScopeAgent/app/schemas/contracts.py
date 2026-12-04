"""Request/response schemas for the contract intelligence API."""

from __future__ import annotations

import base64
import binascii
from datetime import date, datetime
from decimal import Decimal
from enum import Enum
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.domain.changes import ChangeAction, ChangeComparison, ClassifiedStatement, ProposalStatus
from app.domain.documents import InputType, SourceType, Visibility


class _Req(BaseModel):
    model_config = ConfigDict(extra="forbid")


class ProcessingMode(str, Enum):
    AUTO = "auto"    # async for audio or inputs >= ASYNC_THRESHOLD_BYTES, otherwise sync
    SYNC = "sync"
    ASYNC = "async"


class TurnInput(_Req):
    speaker: str | None = Field(default=None, max_length=128)
    text: str = Field(min_length=1, max_length=20_000)
    start_ms: int | None = Field(default=None, ge=0)
    end_ms: int | None = Field(default=None, ge=0)


class DocumentInput(_Req):
    """Exactly one of ``text``, ``content_base64``, ``storage_key`` or ``turns``."""

    text: str | None = Field(default=None, max_length=1_000_000, description="Plain text / message body.")
    content_base64: str | None = Field(default=None, description="File bytes (PDF, DOCX, image, audio, txt).")
    storage_key: str | None = Field(default=None, max_length=1024, description="Key of a backend-stored object.")
    turns: list[TurnInput] | None = Field(default=None, max_length=5000, description="Speaker-attributed transcript.")
    filename: str | None = Field(default=None, max_length=512)
    mime_type: str | None = Field(default=None, max_length=128)
    declared_type: InputType | None = Field(default=None, description="Hint only; content sniffing wins.")

    @model_validator(mode="after")
    def _exactly_one(self) -> "DocumentInput":
        given = [n for n in ("text", "content_base64", "storage_key", "turns") if getattr(self, n)]
        if len(given) != 1:
            raise ValueError("Provide exactly one of text, content_base64, storage_key or turns.")
        return self

    @field_validator("content_base64")
    @classmethod
    def _b64(cls, v: str | None) -> str | None:
        if v is not None:
            try:
                base64.b64decode(v, validate=True)
            except (binascii.Error, ValueError) as exc:
                raise ValueError("content_base64 is not valid base64") from exc
        return v


class VersionInput(_Req):
    version_number: int = Field(ge=1, description="Approved version number assigned by the backend.")
    backend_version_ref: str | None = Field(default=None, max_length=256)
    effective_date: date | None = None
    approved_at: datetime | None = None
    amendment_proposal_id: str | None = Field(
        default=None, description="Proposal this version implements. Required for versions > 1; must be approved."
    )


class AnalyzeContractRequest(_Req):
    contract_id: str = Field(min_length=1, max_length=128, description="Backend contract id.")
    title: str | None = Field(default=None, max_length=512)
    version: VersionInput
    document: DocumentInput
    external_ref: str | None = Field(default=None, max_length=256, description="Backend document id.")
    processing_mode: ProcessingMode = ProcessingMode.AUTO


class ProcessInputRequest(_Req):
    contract_id: str | None = Field(default=None, max_length=128)
    source_type: SourceType
    input: DocumentInput
    external_ref: str | None = Field(default=None, max_length=256, description="Backend message/file id.")
    visibility: Visibility = Visibility.SHARED
    owner_party_role: str | None = Field(default=None, pattern="^(customer|vendor)$")
    occurred_at: datetime | None = None
    processing_mode: ProcessingMode = ProcessingMode.AUTO

    @model_validator(mode="after")
    def _owner_for_private(self) -> "ProcessInputRequest":
        if self.visibility is Visibility.PRIVATE and not self.owner_party_role:
            raise ValueError("owner_party_role is required for private inputs.")
        return self


class ProposeChangesRequest(_Req):
    contract_id: str = Field(min_length=1, max_length=128)
    base_version_number: int | None = Field(default=None, ge=1, description="Defaults to the latest approved version; a stale value is rejected (409).")
    source_id: str | None = Field(default=None, description="An input already processed via /contracts/input/process.")
    input: DocumentInput | None = Field(default=None, description="Or supply the input inline.")
    source_type: SourceType = SourceType.MESSAGE
    external_ref: str | None = Field(default=None, max_length=256)
    visibility: Visibility = Visibility.SHARED
    owner_party_role: str | None = Field(default=None, pattern="^(customer|vendor)$")
    processing_mode: ProcessingMode = ProcessingMode.AUTO

    @model_validator(mode="after")
    def _one_source(self) -> "ProposeChangesRequest":
        if bool(self.source_id) == bool(self.input):
            raise ValueError("Provide exactly one of source_id or input.")
        return self


class StructuredChange(_Req):
    action: ChangeAction
    target: str = Field(min_length=2, max_length=300)
    percent: Decimal | None = None
    amount: Decimal | None = None
    currency: str | None = Field(default=None, min_length=3, max_length=3)
    duration_days: int | None = None
    new_date: date | None = None
    new_text: str | None = Field(default=None, max_length=2000)
    reason: str | None = Field(default=None, max_length=500)


class CompareChangesRequest(_Req):
    contract_id: str = Field(min_length=1, max_length=128)
    base_version_number: int | None = Field(default=None, ge=1)
    text: str | None = Field(default=None, max_length=50_000, description="Free text to interpret, or ...")
    changes: list[StructuredChange] | None = Field(default=None, max_length=50, description="... explicit structured changes.")

    @model_validator(mode="after")
    def _one(self) -> "CompareChangesRequest":
        if bool(self.text) == bool(self.changes):
            raise ValueError("Provide exactly one of text or changes.")
        return self


class CompareChangesResponse(BaseModel):
    contract_id: str
    base_version_number: int
    statements: list[ClassifiedStatement]
    comparisons: list[ChangeComparison]
    persisted: bool = Field(default=False, description="Always false: compare is a read-only dry run.")


class DecisionRequest(_Req):
    status: ProposalStatus = Field(description="pending_approval | approved | rejected | withdrawn | superseded")
    backend_amendment_ref: str | None = Field(default=None, max_length=256)
    decided_by: str | None = Field(default=None, max_length=128)
    decided_at: datetime | None = None
    note: str | None = Field(default=None, max_length=2000)


class QueryRequest(_Req):
    contract_id: str = Field(min_length=1, max_length=128)
    question: str = Field(min_length=3, max_length=2000)
    max_evidence_per_domain: int = Field(default=5, ge=1, le=20)


class JobAccepted(BaseModel):
    job_id: str
    status: str
    job_type: str
    status_url: str


class JobStatusResponse(BaseModel):
    job_id: str
    job_type: str
    status: str = Field(description="queued | running | succeeded | failed")
    attempts: int
    max_attempts: int
    created_at: datetime
    updated_at: datetime
    finished_at: datetime | None
    result: dict[str, Any] | None
    error: dict[str, Any] | None


class ExtractionSummary(BaseModel):
    extractor: str
    confidence: float
    page_count: int | None
    duration_ms: int | None
    ocr_applied: bool
    warnings: list[str]
    segment_count: int
    character_count: int


class FinancialSummary(BaseModel):
    doc_type: str
    document_number: str | None
    currency: str | None
    subtotal: Decimal | None
    tax: Decimal | None
    total: Decimal | None
    line_items: list[dict[str, Any]]
    discrepancies: list[str]
    warnings: list[str]


class ProcessInputResponse(BaseModel):
    source_id: str
    source_type: SourceType
    input_type: InputType
    contract_id: str | None
    extraction: ExtractionSummary
    text_preview: str
    statements: list[ClassifiedStatement] = Field(default_factory=list)
    financial: FinancialSummary | None = None
    indexed_chunks: int
    security_flags: list[str] = Field(default_factory=list)


class ProposalListResponse(BaseModel):
    contract_id: str
    proposals: list[dict[str, Any]]


class AnalysisVersionInfo(BaseModel):
    version_number: int
    contract_version_id: str
    backend_version_ref: str | None
    amendment_proposal_id: str | None
    approved_at: datetime | None
