"""Contract intelligence: the structured result of analysing one contract version."""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from enum import Enum

from pydantic import Field

from app.domain.common import DetectedBy, DomainModel, Evidence

LEGAL_DISCLAIMER = (
    "Automated contract analysis for workflow support. It may be incomplete or "
    "wrong and is not legal advice. Every finding cites its source text; verify "
    "important terms against the original document."
)


class ClauseCategory(str, Enum):
    PARTIES = "parties"
    DEFINITIONS = "definitions"
    SCOPE_OF_WORK = "scope_of_work"
    DELIVERABLES = "deliverables"
    EXCLUSIONS = "exclusions"
    RESPONSIBILITIES = "responsibilities"
    CONTRACT_VALUE = "contract_value"
    PAYMENT_TERMS = "payment_terms"
    TIMELINE = "timeline"
    PENALTIES = "penalties"
    TERMINATION = "termination"
    RENEWAL = "renewal"
    WARRANTY = "warranty"
    LIABILITY = "liability"
    INSURANCE = "insurance"
    CONFIDENTIALITY = "confidentiality"
    DISPUTE_RESOLUTION = "dispute_resolution"
    GOVERNING_LAW = "governing_law"
    CHANGE_MANAGEMENT = "change_management"
    APPROVALS = "approvals"
    GENERAL = "general"


class ContractType(str, Enum):
    CONSTRUCTION_SERVICES = "construction_services"
    PROFESSIONAL_SERVICES = "professional_services"
    SOFTWARE_SERVICES = "software_services"
    SUPPLY = "supply"
    MAINTENANCE = "maintenance"
    NDA = "nda"
    LEASE = "lease"
    OTHER = "other"


class RiskCategory(str, Enum):
    AMBIGUITY = "ambiguity"
    MISSING_INFORMATION = "missing_information"
    MISSING_PROTECTION = "missing_protection"
    CONFLICT = "conflicting_clauses"
    UNBALANCED = "unbalanced_responsibility"
    UNCLEAR_PAYMENT = "unclear_payment"
    FINANCIAL = "financial_risk"
    INCONSISTENT_AMOUNT = "inconsistent_amount"
    INCONSISTENT_DATE = "inconsistent_date"
    UNTRUSTED_INSTRUCTION = "untrusted_instruction"


class Severity(str, Enum):
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"


class Party(DomainModel):
    name: str
    role: str = Field(description="customer | vendor | other")
    defined_as: str | None = Field(default=None, description='Defined term, e.g. "Contractor".')
    evidence: list[Evidence] = Field(default_factory=list)
    confidence: float = Field(ge=0, le=1)


class Clause(DomainModel):
    clause_id: str = Field(description="Stable id within a version, e.g. 'cl-4.2'.")
    number: str | None = Field(default=None, description="Clause number as printed.")
    heading: str | None = None
    category: ClauseCategory
    secondary_categories: list[ClauseCategory] = Field(default_factory=list)
    parent_number: str | None = None
    text: str
    page_start: int | None = None
    page_end: int | None = None
    char_start: int = Field(ge=0)
    char_end: int = Field(ge=0)
    classification_confidence: float = Field(ge=0, le=1)


class Obligation(DomainModel):
    party_role: str = Field(description="customer | vendor | mutual | unspecified")
    description: str
    clause_id: str | None = None
    due: str | None = Field(default=None, description="Timing language, if any.")
    evidence: list[Evidence]
    confidence: float = Field(ge=0, le=1)


class Deadline(DomainModel):
    description: str
    kind: str = Field(description="milestone | completion | start | payment_due | notice | other")
    due_date: date | None = None
    relative_days: int | None = Field(default=None, description="e.g. 30 for 'within 30 days'.")
    clause_id: str | None = None
    evidence: list[Evidence]
    confidence: float = Field(ge=0, le=1)


class FinancialTerm(DomainModel):
    term_type: str = Field(
        description="contract_value | milestone_payment | line_item | rate | penalty | deposit | retention | other"
    )
    description: str
    amount: Decimal | None = None
    currency: str | None = None
    percentage: Decimal | None = None
    clause_id: str | None = None
    evidence: list[Evidence]
    confidence: float = Field(ge=0, le=1)


class TermFinding(DomainModel):
    """A key contractual term (scope item, exclusion, warranty ...)."""

    summary: str
    clause_id: str | None = None
    evidence: list[Evidence]
    confidence: float = Field(ge=0, le=1)


class KeyTerms(DomainModel):
    scope_of_work: list[TermFinding] = Field(default_factory=list)
    deliverables: list[TermFinding] = Field(default_factory=list)
    exclusions: list[TermFinding] = Field(default_factory=list)
    responsibilities: list[TermFinding] = Field(default_factory=list)
    payment_terms: list[TermFinding] = Field(default_factory=list)
    penalties: list[TermFinding] = Field(default_factory=list)
    termination: list[TermFinding] = Field(default_factory=list)
    renewal: list[TermFinding] = Field(default_factory=list)
    warranties: list[TermFinding] = Field(default_factory=list)
    dispute_resolution: list[TermFinding] = Field(default_factory=list)
    approval_requirements: list[TermFinding] = Field(default_factory=list)
    change_management: list[TermFinding] = Field(default_factory=list)


class RiskFinding(DomainModel):
    risk_id: str
    category: RiskCategory
    severity: Severity
    title: str
    description: str
    recommendation: str
    clause_ids: list[str] = Field(default_factory=list)
    evidence: list[Evidence] = Field(
        default_factory=list,
        description="Empty only for findings about something *absent* from the document.",
    )
    confidence: float = Field(ge=0, le=1)
    detected_by: DetectedBy = DetectedBy.RULE


class ContractMetadata(DomainModel):
    title: str | None = None
    contract_type: ContractType
    contract_type_confidence: float = Field(ge=0, le=1)
    effective_date: date | None = None
    completion_date: date | None = None
    currency: str | None = None
    contract_value: Decimal | None = None
    governing_law: str | None = None
    page_count: int | None = None
    clause_count: int = 0
    word_count: int = 0


class AnalysisQuality(DomainModel):
    """How trustworthy this analysis is, measured rather than asserted."""

    analysis_mode: str = Field(description="deterministic | deterministic+llm")
    llm_model: str | None = None
    extraction_confidence: float = Field(ge=0, le=1)
    evidence_items: int = 0
    evidence_validated: int = 0
    llm_findings_accepted: int = 0
    llm_findings_rejected: int = Field(
        default=0, description="LLM findings dropped because their evidence failed validation."
    )
    warnings: list[str] = Field(default_factory=list)


class ContractAnalysisResult(DomainModel):
    analysis_id: str
    contract_id: str
    contract_version_id: str
    version_number: int
    source_id: str
    summary: str
    metadata: ContractMetadata
    parties: list[Party]
    clauses: list[Clause]
    obligations: list[Obligation]
    deadlines: list[Deadline]
    financial_terms: list[FinancialTerm]
    key_terms: KeyTerms
    risks: list[RiskFinding]
    ambiguities: list[RiskFinding]
    missing_information: list[RiskFinding]
    recommendations: list[str]
    quality: AnalysisQuality
    disclaimer: str = LEGAL_DISCLAIMER
    analyzed_at: datetime
