"""Retrieval planning and evidence-backed answers."""

from __future__ import annotations

from datetime import datetime
from enum import Enum

from pydantic import Field

from app.domain.common import DomainModel


class DataDomain(str, Enum):
    CONTRACT = "contract"
    CONVERSATION = "conversation"
    FINANCIAL = "financial"
    AMENDMENT = "amendment"


class TemporalScope(str, Enum):
    LATEST = "latest"          # latest approved contract version
    ALL_VERSIONS = "all_versions"
    SPECIFIC_VERSION = "specific_version"


class RetrievalPlan(DomainModel):
    question: str
    domains: list[DataDomain]
    denied_domains: list[DataDomain] = Field(
        default_factory=list, description="Wanted but not permitted for this actor."
    )
    named_domains: list[DataDomain] = Field(
        default_factory=list, description="Domains the question names explicitly (others are searched for discovery only)."
    )
    temporal_scope: TemporalScope
    version_number: int | None = None
    key_terms: list[str]
    relational_steps: list[str] = Field(description="Known-relationship lookups to run.")
    rationale: str


class EvidenceItem(DomainModel):
    evidence_id: str = Field(description="Chunk id; citations must reference these.")
    domain: DataDomain
    source_id: str
    source_type: str
    external_ref: str | None = None
    text: str = Field(description="Indexed text, including a context header (what was searched).")
    quote: str | None = Field(default=None, description="Verbatim span of the source document (null for derived records).")
    char_start: int | None = Field(default=None, description="Offset of `quote` in the source's normalized text.")
    char_end: int | None = None
    derived: bool = Field(default=False, description="True for service-generated records (e.g. amendment summaries), which are not quotes.")
    score: float
    score_breakdown: dict[str, float]
    page_number: int | None = None
    clause_id: str | None = None
    clause_number: str | None = None
    contract_version_number: int | None = None
    start_ms: int | None = None
    speaker: str | None = None
    created_at: datetime | None = None


class Fact(DomainModel):
    """A relationally established fact (not inferred by similarity)."""

    statement: str
    kind: str
    evidence_ids: list[str] = Field(default_factory=list)


class Citation(DomainModel):
    evidence_id: str
    valid: bool


class QueryAnswer(DomainModel):
    answer: str
    answer_mode: str = Field(description="extractive | llm_grounded")
    facts: list[Fact]
    evidence: list[EvidenceItem]
    citations: list[Citation]
    unsupported_claims: list[str] = Field(
        default_factory=list, description="Answer sentences removed because no valid citation backed them."
    )
    plan: RetrievalPlan
    latency_ms: float
