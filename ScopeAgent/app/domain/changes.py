"""Change intelligence: statements, extracted change requests, comparisons and
the amendment proposal handed to the backend's approval workflow."""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from enum import Enum

from pydantic import Field

from app.domain.common import DetectedBy, DomainModel, Evidence, Money


class StatementType(str, Enum):
    PROPOSED_AMENDMENT = "proposed_amendment"
    CLARIFICATION = "clarification"
    NEW_INFORMATION = "new_information"
    EXISTING_TERM_CORRECTION = "existing_term_correction"
    CONTRADICTION = "contradiction"
    GENERAL_DISCUSSION = "general_discussion"
    NON_CONTRACTUAL = "non_contractual"


class ChangeAction(str, Enum):
    INCREASE_AMOUNT = "increase_amount"
    DECREASE_AMOUNT = "decrease_amount"
    SET_AMOUNT = "set_amount"
    EXTEND_DEADLINE = "extend_deadline"
    SHORTEN_DEADLINE = "shorten_deadline"
    SET_DEADLINE = "set_deadline"
    ADD_SCOPE = "add_scope"
    REMOVE_SCOPE = "remove_scope"
    MODIFY_TERM = "modify_term"

    @property
    def domain(self) -> str:
        if self in (ChangeAction.INCREASE_AMOUNT, ChangeAction.DECREASE_AMOUNT, ChangeAction.SET_AMOUNT):
            return "financial"
        if self in (ChangeAction.EXTEND_DEADLINE, ChangeAction.SHORTEN_DEADLINE, ChangeAction.SET_DEADLINE):
            return "timeline"
        if self in (ChangeAction.ADD_SCOPE, ChangeAction.REMOVE_SCOPE):
            return "scope"
        return "other"


class ProposalStatus(str, Enum):
    """AI-side mirror of the backend-owned approval state.

    The AI only ever writes ``proposed``. Every other value is recorded when
    the backend reports a decision; the backend remains the source of truth.
    """

    PROPOSED = "proposed"
    PENDING_APPROVAL = "pending_approval"
    APPROVED = "approved"
    REJECTED = "rejected"
    WITHDRAWN = "withdrawn"
    SUPERSEDED = "superseded"


class ClassifiedStatement(DomainModel):
    statement_id: str
    text: str
    statement_type: StatementType
    speaker: str | None = None
    rationale: str
    evidence: list[Evidence]
    confidence: float = Field(ge=0, le=1)
    detected_by: DetectedBy = DetectedBy.RULE


class ChangeRequest(DomainModel):
    """What someone asked for, before it is checked against the contract."""

    request_id: str
    statement_id: str
    action: ChangeAction
    target: str = Field(description="What the change is about, e.g. 'installation price'.")
    percent: Decimal | None = None
    amount: Money | None = None
    duration_days: int | None = None
    new_date: date | None = None
    new_text: str | None = None
    reason: str | None = None
    requested_by: str | None = Field(default=None, description="Speaker or party role.")
    evidence: list[Evidence]
    missing_information: list[str] = Field(default_factory=list)
    confidence: float = Field(ge=0, le=1)
    detected_by: DetectedBy = DetectedBy.RULE


class ClauseMatch(DomainModel):
    clause_id: str
    clause_number: str | None
    heading: str | None
    category: str
    score: float
    matched_terms: list[str] = Field(default_factory=list)
    method: str = Field(description="lexical | hybrid | lexical+hybrid")


class FinancialImpact(DomainModel):
    currency: str | None = None
    existing_amount: Decimal | None = None
    proposed_amount: Decimal | None = None
    delta: Decimal | None = None
    delta_percent: Decimal | None = None
    contract_value_before: Decimal | None = None
    contract_value_after: Decimal | None = None
    significant: bool = False
    basis: str = Field(description="How the figures were derived (deterministic arithmetic, quotation, unknown).")


class TimelineImpact(DomainModel):
    existing_date: date | None = None
    proposed_date: date | None = None
    delta_days: int | None = None
    affected_milestones: list[str] = Field(default_factory=list)
    exceeds_completion_date: bool = False


class Issue(DomainModel):
    kind: str = Field(description="conflict | missing_information | stale_version | pending_overlap | contradiction | warning")
    message: str
    evidence: list[Evidence] = Field(default_factory=list)


class ChangeComparison(DomainModel):
    request_id: str
    action: ChangeAction
    target: str
    matched_clause: ClauseMatch | None
    original_clause_text: str | None
    existing_value: str | None
    proposed_value: str | None
    what_changes: str
    unchanged: list[str] = Field(default_factory=list)
    financial_impact: FinancialImpact | None = None
    timeline_impact: TimelineImpact | None = None
    downstream_effects: list[str] = Field(default_factory=list)
    issues: list[Issue] = Field(default_factory=list)
    related_evidence: list[Evidence] = Field(default_factory=list)
    confidence: float = Field(ge=0, le=1)


class ApprovalRequirement(DomainModel):
    party_role: str
    party_name: str | None = None
    reason: str
    evidence: list[Evidence] = Field(default_factory=list)


class ProposedChange(DomainModel):
    change_id: str
    contract_id: str
    base_version_number: int
    original_clause_id: str | None
    original_clause_number: str | None
    original_clause_text: str | None
    proposed_clause_text: str | None
    change_type: ChangeAction
    summary: str
    reason: str | None
    supporting_evidence: list[Evidence]
    financial_impact: FinancialImpact | None
    timeline_impact: TimelineImpact | None
    downstream_effects: list[str] = Field(default_factory=list)
    affected_parties: list[str]
    approval_requirements: list[ApprovalRequirement]
    issues: list[Issue] = Field(default_factory=list)
    confidence: float = Field(ge=0, le=1)
    consolidated_clause_text: str | None = Field(
        default=None,
        description="The clause after applying every change in this proposal that touches it. "
        "Use this, not proposed_clause_text, to build the next contract version.",
    )
    related_change_ids: list[str] = Field(default_factory=list, description="Other changes to the same clause.")
    drafting_method: str = Field(description="deterministic_substitution | llm_draft | none")
    validation_checks: list[str] = Field(default_factory=list)
    ready_for_approval: bool = Field(
        description="False when blocking issues or missing information must be resolved first."
    )


class ChangeProposalSet(DomainModel):
    proposal_id: str
    contract_id: str
    base_version_number: int
    status: ProposalStatus
    source_id: str | None
    statements: list[ClassifiedStatement]
    changes: list[ProposedChange]
    non_actionable_statements: list[ClassifiedStatement]
    requires_approval_from: list[ApprovalRequirement]
    issues: list[Issue] = Field(default_factory=list)
    total_financial_delta: Decimal | None = Field(
        default=None, description="Sum of known financial deltas across changes (excludes unpriced changes)."
    )
    currency: str | None = None
    analysis_mode: str
    created_at: datetime
    disclaimer: str = (
        "AI-generated proposal. It does not modify the contract. Only the backend "
        "approval workflow can create a new approved contract version."
    )


class ApprovalDecision(DomainModel):
    status: ProposalStatus
    backend_amendment_ref: str | None = None
    decided_by: str | None = None
    decided_at: datetime | None = None
    note: str | None = None
