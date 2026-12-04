from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.exceptions import ConflictError, NotFoundError
from app.core.security import RequestContext
from app.domain.changes import ApprovalDecision, ChangeProposalSet, ProposalStatus
from app.persistence.models import ApprovalEvent, ChangeProposal, Contract, ContractVersion, ProposedChangeRow

#: Allowed transitions of the AI-side mirror. Terminal states never change,
#: so a rejected proposal can never be resurrected into an approved one here.
_TRANSITIONS: dict[str, set[str]] = {
    "proposed": {"pending_approval", "approved", "rejected", "withdrawn", "superseded"},
    "pending_approval": {"approved", "rejected", "withdrawn", "superseded"},
    "approved": set(),
    "rejected": set(),
    "withdrawn": set(),
    "superseded": set(),
}


class AmendmentRepository:
    def __init__(self, session: Session) -> None:
        self.s = session

    def save(self, ctx: RequestContext, contract: Contract, base: ContractVersion, ps: ChangeProposalSet,
             source_id: uuid.UUID | None, clause_ids: dict[str, uuid.UUID]) -> ChangeProposal:
        row = ChangeProposal(
            id=uuid.UUID(ps.proposal_id), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, contract_pk=contract.id,
            base_version_id=base.id, source_document_id=source_id, status=ps.status.value, analysis_mode=ps.analysis_mode,
            created_by=ctx.actor_user_id, result=ps.model_dump(mode="json"),
        )
        self.s.add(row)
        self.s.flush()
        for i, ch in enumerate(ps.changes):
            fi = ch.financial_impact
            self.s.add(ProposedChangeRow(
                proposal_id=row.id, ordinal=i, change_type=ch.change_type.value,
                original_clause_id=clause_ids.get(ch.original_clause_id or ""), original_clause_text=ch.original_clause_text,
                proposed_clause_text=ch.proposed_clause_text, summary=ch.summary, reason=ch.reason,
                financial_delta=fi.delta if fi else None, currency=fi.currency if fi else None,
                timeline_delta_days=ch.timeline_impact.delta_days if ch.timeline_impact else None, confidence=ch.confidence,
                ready_for_approval=ch.ready_for_approval,
                approval_requirements=[r.model_dump(mode="json") for r in ch.approval_requirements],
                evidence=[e.model_dump(mode="json") for e in ch.supporting_evidence],
                issues=[i.model_dump(mode="json") for i in ch.issues],
            ))
        self.s.flush()
        return row

    def get(self, ctx: RequestContext, proposal_id: str) -> ChangeProposal:
        try:
            pid = uuid.UUID(proposal_id)
        except ValueError as exc:
            raise NotFoundError("Proposal not found.") from exc
        row = self.s.scalar(select(ChangeProposal).where(
            ChangeProposal.id == pid, ChangeProposal.tenant_id == ctx.tenant_id, ChangeProposal.workspace_id == ctx.workspace_id))
        if row is None:
            raise NotFoundError("Proposal not found.", details={"proposal_id": proposal_id})
        return row

    def list(self, ctx: RequestContext, contract: Contract, status: str | None = None) -> list[ChangeProposal]:
        q = select(ChangeProposal).where(ChangeProposal.tenant_id == ctx.tenant_id, ChangeProposal.contract_pk == contract.id)
        if status:
            q = q.where(ChangeProposal.status == status)
        return list(self.s.scalars(q.order_by(ChangeProposal.created_at.desc())))

    def pending_clause_keys(self, contract: Contract, base: ContractVersion) -> dict[str, str]:
        rows = self.s.scalars(select(ChangeProposal).where(
            ChangeProposal.contract_pk == contract.id, ChangeProposal.base_version_id == base.id,
            ChangeProposal.status.in_(["proposed", "pending_approval"])))
        out: dict[str, str] = {}
        for p in rows:
            for ch in p.result.get("changes", []):
                if ch.get("original_clause_id"):
                    out[ch["original_clause_id"]] = str(p.id)
        return out

    def record_decision(self, ctx: RequestContext, proposal: ChangeProposal, d: ApprovalDecision) -> ChangeProposal:
        if d.status.value not in _TRANSITIONS.get(proposal.status, set()):
            raise ConflictError(
                f"Cannot move a proposal from '{proposal.status}' to '{d.status.value}'.",
                details={"current_status": proposal.status, "allowed": sorted(_TRANSITIONS.get(proposal.status, set()))},
            )
        self.s.add(ApprovalEvent(proposal_id=proposal.id, status=d.status.value, backend_amendment_ref=d.backend_amendment_ref,
                                 decided_by=d.decided_by, decided_at=d.decided_at, note=d.note, recorded_by=ctx.actor_user_id))
        proposal.status = d.status.value
        if d.backend_amendment_ref:
            proposal.backend_amendment_ref = d.backend_amendment_ref
        result = dict(proposal.result)
        result["status"] = d.status.value
        proposal.result = result
        proposal.updated_at = datetime.now().astimezone()
        self.s.flush()
        return proposal

    def events(self, proposal: ChangeProposal) -> list[ApprovalEvent]:
        return list(self.s.scalars(select(ApprovalEvent).where(ApprovalEvent.proposal_id == proposal.id).order_by(ApprovalEvent.created_at)))

    def to_domain(self, row: ChangeProposal) -> ChangeProposalSet:
        ps = ChangeProposalSet.model_validate(row.result)
        ps.status = ProposalStatus(row.status)
        return ps
