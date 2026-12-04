"""ORM models, grouped by the six logical data domains.

One PostgreSQL database, one schema per domain:

=====================  =====================================================
schema                 holds
=====================  =====================================================
``documents``          source file references, extractions, segments
``contract_intel``     contracts, approved versions, clauses, terms, risks
``conversation_intel`` statements derived from messages / transcripts
``financial_intel``    quotations, invoices, line items, discrepancies
``retrieval``          chunks + embeddings + full-text vectors
``amendment_intel``    proposals, proposed changes, approval-event mirror
``ops``                background jobs and idempotency
=====================  =====================================================

Schemas give logical separation (permissions, backups, ownership can differ
per domain) while foreign keys keep relational integrity across them. Every
row carries ``tenant_id`` and ``workspace_id`` either directly or through a
parent that does.
"""

from __future__ import annotations

import uuid
from datetime import date, datetime
from decimal import Decimal
from typing import Any

from pgvector.sqlalchemy import Vector
from sqlalchemy import (
    BigInteger,
    Boolean,
    Computed,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.dialects.postgresql import ARRAY, JSONB, TSVECTOR, UUID
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

from app.core.config import EMBEDDING_DIMENSIONS


class Base(DeclarativeBase):
    pass


def _pk() -> Mapped[uuid.UUID]:
    return mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)


def _created() -> Mapped[datetime]:
    return mapped_column(DateTime(timezone=True), server_default=func.now(), nullable=False)


# =========================================================================
# documents
# =========================================================================
class SourceDocument(Base):
    """A reference to an original input. Bytes stay in object storage."""

    __tablename__ = "source_documents"
    __table_args__ = (
        Index("ix_source_docs_scope", "tenant_id", "workspace_id", "contract_id", "source_type"),
        {"schema": "documents"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    contract_id: Mapped[str | None] = mapped_column(String(128))
    external_ref: Mapped[str | None] = mapped_column(String(256))
    source_type: Mapped[str] = mapped_column(String(32), nullable=False)
    input_type: Mapped[str] = mapped_column(String(16), nullable=False)
    filename: Mapped[str | None] = mapped_column(String(512))
    mime_type: Mapped[str | None] = mapped_column(String(128))
    byte_size: Mapped[int] = mapped_column(BigInteger, nullable=False)
    sha256: Mapped[str] = mapped_column(String(64), nullable=False)
    storage_key: Mapped[str | None] = mapped_column(String(1024))
    visibility: Mapped[str] = mapped_column(String(16), nullable=False, default="shared")
    owner_party_role: Mapped[str | None] = mapped_column(String(16))
    uploaded_by: Mapped[str | None] = mapped_column(String(128))
    occurred_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = _created()


class Extraction(Base):
    __tablename__ = "extractions"
    __table_args__ = {"schema": "documents"}

    id: Mapped[uuid.UUID] = _pk()
    source_document_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("documents.source_documents.id"), nullable=False, index=True
    )
    extractor: Mapped[str] = mapped_column(String(64), nullable=False)
    extractor_version: Mapped[str] = mapped_column(String(32), nullable=False)
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    page_count: Mapped[int | None] = mapped_column(Integer)
    duration_ms: Mapped[int | None] = mapped_column(Integer)
    language: Mapped[str | None] = mapped_column(String(16))
    ocr_applied: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    text: Mapped[str] = mapped_column(Text, nullable=False)
    warnings: Mapped[list[str]] = mapped_column(JSONB, nullable=False, default=list)
    metadata_: Mapped[dict[str, Any]] = mapped_column("metadata", JSONB, nullable=False, default=dict)
    created_at: Mapped[datetime] = _created()


class ExtractionSegment(Base):
    __tablename__ = "extraction_segments"
    __table_args__ = (
        UniqueConstraint("extraction_id", "seq"),
        {"schema": "documents"},
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    extraction_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("documents.extractions.id"), nullable=False
    )
    seq: Mapped[int] = mapped_column(Integer, nullable=False)
    kind: Mapped[str] = mapped_column(String(16), nullable=False)
    text: Mapped[str] = mapped_column(Text, nullable=False)
    char_start: Mapped[int] = mapped_column(Integer, nullable=False)
    char_end: Mapped[int] = mapped_column(Integer, nullable=False)
    page_number: Mapped[int | None] = mapped_column(Integer)
    start_ms: Mapped[int | None] = mapped_column(Integer)
    end_ms: Mapped[int | None] = mapped_column(Integer)
    speaker: Mapped[str | None] = mapped_column(String(128))
    confidence: Mapped[float] = mapped_column(Float, nullable=False, default=1.0)


# =========================================================================
# contract_intel
# =========================================================================
class Contract(Base):
    __tablename__ = "contracts"
    __table_args__ = (
        UniqueConstraint("tenant_id", "contract_id", name="uq_contract_tenant_ref"),
        Index("ix_contracts_workspace", "tenant_id", "workspace_id"),
        {"schema": "contract_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    contract_id: Mapped[str] = mapped_column(String(128), nullable=False, comment="Backend's contract id")
    title: Mapped[str | None] = mapped_column(String(512))
    created_at: Mapped[datetime] = _created()


class ContractVersion(Base):
    """An *approved* contract version, as created by the backend. Insert-only."""

    __tablename__ = "contract_versions"
    __table_args__ = (
        UniqueConstraint("contract_pk", "version_number", name="uq_contract_version_number"),
        {"schema": "contract_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    contract_pk: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.contracts.id"), nullable=False)
    version_number: Mapped[int] = mapped_column(Integer, nullable=False)
    source_document_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("documents.source_documents.id"), nullable=False
    )
    extraction_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("documents.extractions.id"), nullable=False)
    backend_version_ref: Mapped[str | None] = mapped_column(String(256))
    amendment_proposal_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("amendment_intel.change_proposals.id", use_alter=True, name="fk_version_proposal")
    )
    effective_date: Mapped[date | None] = mapped_column(Date)
    approved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = _created()


class ContractAnalysisRow(Base):
    __tablename__ = "analyses"
    __table_args__ = (
        Index("ix_analyses_version_created", "contract_version_id", "created_at"),
        {"schema": "contract_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    contract_version_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("contract_intel.contract_versions.id"), nullable=False
    )
    analysis_mode: Mapped[str] = mapped_column(String(32), nullable=False)
    llm_model: Mapped[str | None] = mapped_column(String(128))
    summary: Mapped[str] = mapped_column(Text, nullable=False)
    contract_type: Mapped[str] = mapped_column(String(32), nullable=False)
    contract_value: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    currency: Mapped[str | None] = mapped_column(String(3))
    #: Immutable snapshot of the API response, for audit and reproducibility.
    #: Queryable facts live in the normalized tables below.
    result: Mapped[dict[str, Any]] = mapped_column(JSONB, nullable=False)
    created_at: Mapped[datetime] = _created()


class PartyRow(Base):
    __tablename__ = "parties"
    __table_args__ = {"schema": "contract_intel"}

    id: Mapped[uuid.UUID] = _pk()
    analysis_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.analyses.id"), nullable=False, index=True)
    name: Mapped[str] = mapped_column(String(512), nullable=False)
    role: Mapped[str] = mapped_column(String(16), nullable=False)
    defined_as: Mapped[str | None] = mapped_column(String(128))
    confidence: Mapped[float] = mapped_column(Float, nullable=False)


class ClauseRow(Base):
    __tablename__ = "clauses"
    __table_args__ = (
        UniqueConstraint("analysis_id", "clause_key"),
        Index("ix_clauses_version_category", "contract_version_id", "category"),
        {"schema": "contract_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    analysis_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.analyses.id"), nullable=False)
    contract_version_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("contract_intel.contract_versions.id"), nullable=False
    )
    clause_key: Mapped[str] = mapped_column(String(64), nullable=False)
    number: Mapped[str | None] = mapped_column(String(32))
    heading: Mapped[str | None] = mapped_column(String(512))
    category: Mapped[str] = mapped_column(String(32), nullable=False)
    secondary_categories: Mapped[list[str]] = mapped_column(ARRAY(String(32)), nullable=False, default=list)
    parent_number: Mapped[str | None] = mapped_column(String(32))
    text: Mapped[str] = mapped_column(Text, nullable=False)
    page_start: Mapped[int | None] = mapped_column(Integer)
    page_end: Mapped[int | None] = mapped_column(Integer)
    char_start: Mapped[int] = mapped_column(Integer, nullable=False)
    char_end: Mapped[int] = mapped_column(Integer, nullable=False)
    ordinal: Mapped[int] = mapped_column(Integer, nullable=False)
    confidence: Mapped[float] = mapped_column(Float, nullable=False)


class _AnalysisChild:
    """Columns shared by facts extracted from one analysis."""

    id: Mapped[uuid.UUID] = _pk()
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    evidence: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False, default=list)


class ObligationRow(_AnalysisChild, Base):
    __tablename__ = "obligations"
    __table_args__ = {"schema": "contract_intel"}

    analysis_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.analyses.id"), nullable=False, index=True)
    clause_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.clauses.id"))
    party_role: Mapped[str] = mapped_column(String(16), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    due: Mapped[str | None] = mapped_column(String(256))


class DeadlineRow(_AnalysisChild, Base):
    __tablename__ = "deadlines"
    __table_args__ = {"schema": "contract_intel"}

    analysis_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.analyses.id"), nullable=False, index=True)
    clause_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.clauses.id"))
    description: Mapped[str] = mapped_column(Text, nullable=False)
    kind: Mapped[str] = mapped_column(String(32), nullable=False)
    due_date: Mapped[date | None] = mapped_column(Date)
    relative_days: Mapped[int | None] = mapped_column(Integer)


class FinancialTermRow(_AnalysisChild, Base):
    __tablename__ = "financial_terms"
    __table_args__ = {"schema": "contract_intel"}

    analysis_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.analyses.id"), nullable=False, index=True)
    clause_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.clauses.id"))
    term_type: Mapped[str] = mapped_column(String(32), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    amount: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    currency: Mapped[str | None] = mapped_column(String(3))
    percentage: Mapped[Decimal | None] = mapped_column(Numeric(7, 3))


class RiskFindingRow(_AnalysisChild, Base):
    __tablename__ = "risk_findings"
    __table_args__ = {"schema": "contract_intel"}

    analysis_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.analyses.id"), nullable=False, index=True)
    risk_key: Mapped[str] = mapped_column(String(64), nullable=False)
    category: Mapped[str] = mapped_column(String(32), nullable=False)
    severity: Mapped[str] = mapped_column(String(8), nullable=False)
    title: Mapped[str] = mapped_column(String(512), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    recommendation: Mapped[str] = mapped_column(Text, nullable=False)
    clause_keys: Mapped[list[str]] = mapped_column(ARRAY(String(64)), nullable=False, default=list)
    detected_by: Mapped[str] = mapped_column(String(16), nullable=False)


# =========================================================================
# conversation_intel
# =========================================================================
class StatementRow(Base):
    """An AI-derived statement. The canonical message stays in the backend."""

    __tablename__ = "statements"
    __table_args__ = (
        Index("ix_statements_scope", "tenant_id", "workspace_id", "contract_pk", "statement_type"),
        {"schema": "conversation_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    contract_pk: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.contracts.id"))
    source_document_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("documents.source_documents.id"), nullable=False)
    statement_key: Mapped[str] = mapped_column(String(64), nullable=False)
    statement_type: Mapped[str] = mapped_column(String(32), nullable=False)
    speaker: Mapped[str | None] = mapped_column(String(128))
    text: Mapped[str] = mapped_column(Text, nullable=False)
    rationale: Mapped[str] = mapped_column(Text, nullable=False)
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    detected_by: Mapped[str] = mapped_column(String(16), nullable=False)
    char_start: Mapped[int | None] = mapped_column(Integer)
    char_end: Mapped[int | None] = mapped_column(Integer)
    start_ms: Mapped[int | None] = mapped_column(Integer)
    created_at: Mapped[datetime] = _created()


# =========================================================================
# financial_intel
# =========================================================================
class FinancialDocument(Base):
    __tablename__ = "financial_documents"
    __table_args__ = (
        Index("ix_fin_docs_scope", "tenant_id", "workspace_id", "contract_pk", "doc_type", "created_at"),
        {"schema": "financial_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    contract_pk: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.contracts.id"))
    source_document_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("documents.source_documents.id"), nullable=False)
    doc_type: Mapped[str] = mapped_column(String(16), nullable=False)
    document_number: Mapped[str | None] = mapped_column(String(128))
    issued_on: Mapped[date | None] = mapped_column(Date)
    currency: Mapped[str | None] = mapped_column(String(3))
    subtotal: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    tax_amount: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    total_amount: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    created_at: Mapped[datetime] = _created()


class LineItem(Base):
    __tablename__ = "line_items"
    __table_args__ = {"schema": "financial_intel"}

    id: Mapped[uuid.UUID] = _pk()
    financial_document_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("financial_intel.financial_documents.id"), nullable=False, index=True
    )
    line_no: Mapped[int] = mapped_column(Integer, nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    quantity: Mapped[Decimal | None] = mapped_column(Numeric(12, 3))
    unit_price: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    amount: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    page_number: Mapped[int | None] = mapped_column(Integer)
    char_start: Mapped[int | None] = mapped_column(Integer)
    char_end: Mapped[int | None] = mapped_column(Integer)


class Discrepancy(Base):
    __tablename__ = "discrepancies"
    __table_args__ = {"schema": "financial_intel"}

    id: Mapped[uuid.UUID] = _pk()
    financial_document_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("financial_intel.financial_documents.id"), nullable=False, index=True
    )
    contract_version_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.contract_versions.id"))
    line_item_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("financial_intel.line_items.id"))
    kind: Mapped[str] = mapped_column(String(32), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    evidence: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False, default=list)
    created_at: Mapped[datetime] = _created()


# =========================================================================
# retrieval
# =========================================================================
class Chunk(Base):
    """A retrievable unit. Carries its source and every known relationship id,
    so retrieval never has to rediscover relationships through embeddings."""

    __tablename__ = "chunks"
    __table_args__ = (
        Index("ix_chunks_scope", "tenant_id", "workspace_id", "domain", "contract_pk"),
        Index("ix_chunks_version", "contract_version_id"),
        Index("ix_chunks_tsv", "tsv", postgresql_using="gin"),
        Index(
            "ix_chunks_embedding_hnsw",
            "embedding",
            postgresql_using="hnsw",
            postgresql_ops={"embedding": "vector_cosine_ops"},
        ),
        {"schema": "retrieval"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    domain: Mapped[str] = mapped_column(String(16), nullable=False)
    contract_pk: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.contracts.id"))
    contract_version_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.contract_versions.id"))
    source_document_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("documents.source_documents.id"), nullable=False)
    source_type: Mapped[str] = mapped_column(String(32), nullable=False)
    clause_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.clauses.id"))
    financial_document_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("financial_intel.financial_documents.id"))
    statement_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("conversation_intel.statements.id"))
    proposal_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("amendment_intel.change_proposals.id"))
    chunk_index: Mapped[int] = mapped_column(Integer, nullable=False)
    text: Mapped[str] = mapped_column(Text, nullable=False)
    page_number: Mapped[int | None] = mapped_column(Integer)
    start_ms: Mapped[int | None] = mapped_column(Integer)
    speaker: Mapped[str | None] = mapped_column(String(128))
    char_start: Mapped[int | None] = mapped_column(Integer)
    char_end: Mapped[int | None] = mapped_column(Integer)
    visibility: Mapped[str] = mapped_column(String(16), nullable=False)
    owner_party_role: Mapped[str | None] = mapped_column(String(16))
    embedding: Mapped[list[float]] = mapped_column(Vector(EMBEDDING_DIMENSIONS), nullable=False)
    embedding_model: Mapped[str] = mapped_column(String(128), nullable=False)
    tsv: Mapped[Any] = mapped_column(
        TSVECTOR, Computed("to_tsvector('english', text)", persisted=True)
    )
    metadata_: Mapped[dict[str, Any]] = mapped_column("metadata", JSONB, nullable=False, default=dict)
    created_at: Mapped[datetime] = _created()


# =========================================================================
# amendment_intel
# =========================================================================
class ChangeProposal(Base):
    __tablename__ = "change_proposals"
    __table_args__ = (
        Index("ix_proposals_contract_status", "tenant_id", "contract_pk", "status"),
        {"schema": "amendment_intel"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    contract_pk: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.contracts.id"), nullable=False)
    base_version_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("contract_intel.contract_versions.id"), nullable=False)
    source_document_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("documents.source_documents.id"))
    status: Mapped[str] = mapped_column(String(24), nullable=False, default="proposed")
    analysis_mode: Mapped[str] = mapped_column(String(32), nullable=False)
    created_by: Mapped[str] = mapped_column(String(128), nullable=False)
    backend_amendment_ref: Mapped[str | None] = mapped_column(String(256))
    result: Mapped[dict[str, Any]] = mapped_column(JSONB, nullable=False)
    created_at: Mapped[datetime] = _created()
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False
    )


class ProposedChangeRow(Base):
    """One proposed change. Insert-only: a revision is a new proposal."""

    __tablename__ = "proposed_changes"
    __table_args__ = {"schema": "amendment_intel"}

    id: Mapped[uuid.UUID] = _pk()
    proposal_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("amendment_intel.change_proposals.id"), nullable=False, index=True)
    ordinal: Mapped[int] = mapped_column(Integer, nullable=False)
    change_type: Mapped[str] = mapped_column(String(32), nullable=False)
    original_clause_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("contract_intel.clauses.id"))
    original_clause_text: Mapped[str | None] = mapped_column(Text)
    proposed_clause_text: Mapped[str | None] = mapped_column(Text)
    summary: Mapped[str] = mapped_column(Text, nullable=False)
    reason: Mapped[str | None] = mapped_column(Text)
    financial_delta: Mapped[Decimal | None] = mapped_column(Numeric(16, 2))
    currency: Mapped[str | None] = mapped_column(String(3))
    timeline_delta_days: Mapped[int | None] = mapped_column(Integer)
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    ready_for_approval: Mapped[bool] = mapped_column(Boolean, nullable=False)
    approval_requirements: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False, default=list)
    evidence: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False, default=list)
    issues: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False, default=list)


class ApprovalEvent(Base):
    """Append-only mirror of decisions the backend reports. Audit trail."""

    __tablename__ = "approval_events"
    __table_args__ = {"schema": "amendment_intel"}

    id: Mapped[uuid.UUID] = _pk()
    proposal_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("amendment_intel.change_proposals.id"), nullable=False, index=True)
    status: Mapped[str] = mapped_column(String(24), nullable=False)
    backend_amendment_ref: Mapped[str | None] = mapped_column(String(256))
    decided_by: Mapped[str | None] = mapped_column(String(128))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    note: Mapped[str | None] = mapped_column(Text)
    recorded_by: Mapped[str] = mapped_column(String(128), nullable=False)
    created_at: Mapped[datetime] = _created()


# =========================================================================
# ops
# =========================================================================
class Job(Base):
    __tablename__ = "jobs"
    __table_args__ = (
        Index(
            "uq_jobs_idempotency",
            "tenant_id",
            "job_type",
            "idempotency_key",
            unique=True,
            postgresql_where="idempotency_key IS NOT NULL",
        ),
        Index("ix_jobs_queue", "status", "run_after"),
        {"schema": "ops"},
    )

    id: Mapped[uuid.UUID] = _pk()
    tenant_id: Mapped[str] = mapped_column(String(128), nullable=False)
    workspace_id: Mapped[str] = mapped_column(String(128), nullable=False)
    job_type: Mapped[str] = mapped_column(String(32), nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="queued")
    idempotency_key: Mapped[str | None] = mapped_column(String(128))
    request_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    payload: Mapped[dict[str, Any]] = mapped_column(JSONB, nullable=False)
    context: Mapped[dict[str, Any]] = mapped_column(JSONB, nullable=False)
    result: Mapped[dict[str, Any] | None] = mapped_column(JSONB)
    error: Mapped[dict[str, Any] | None] = mapped_column(JSONB)
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    max_attempts: Mapped[int] = mapped_column(Integer, nullable=False, default=3)
    run_after: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), nullable=False)
    locked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    locked_by: Mapped[str | None] = mapped_column(String(128))
    created_at: Mapped[datetime] = _created()
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False
    )
    finished_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
