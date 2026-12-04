from __future__ import annotations

import uuid
from datetime import date, datetime

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.exceptions import NotFoundError
from app.core.security import RequestContext
from app.domain.contract import ContractAnalysisResult
from app.persistence.models import (
    ClauseRow,
    Contract,
    ContractAnalysisRow,
    ContractVersion,
    DeadlineRow,
    FinancialTermRow,
    ObligationRow,
    PartyRow,
    RiskFindingRow,
)


def _ev(evidence) -> list[dict]:  # type: ignore[no-untyped-def]
    return [e.model_dump(mode="json") for e in evidence]


class ContractRepository:
    def __init__(self, session: Session) -> None:
        self.s = session

    def find(self, ctx: RequestContext, contract_id: str) -> Contract | None:
        return self.s.scalar(select(Contract).where(
            Contract.tenant_id == ctx.tenant_id, Contract.workspace_id == ctx.workspace_id, Contract.contract_id == contract_id))

    def get(self, ctx: RequestContext, contract_id: str) -> Contract:
        c = self.find(ctx, contract_id)
        if c is None:
            raise NotFoundError("Contract not found in this workspace.", details={"contract_id": contract_id})
        return c

    def get_or_create(self, ctx: RequestContext, contract_id: str, title: str | None) -> Contract:
        c = self.find(ctx, contract_id)
        if c:
            return c
        other = self.s.scalar(select(Contract).where(Contract.tenant_id == ctx.tenant_id, Contract.contract_id == contract_id))
        if other is not None:  # same id registered to another workspace of this tenant
            raise NotFoundError("Contract not found in this workspace.", details={"contract_id": contract_id})
        c = Contract(id=uuid.uuid4(), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, contract_id=contract_id, title=title)
        self.s.add(c)
        self.s.flush()
        return c

    def latest_version(self, contract: Contract) -> ContractVersion | None:
        return self.s.scalar(select(ContractVersion).where(ContractVersion.contract_pk == contract.id)
                             .order_by(ContractVersion.version_number.desc()).limit(1))

    def version(self, contract: Contract, number: int) -> ContractVersion | None:
        return self.s.scalar(select(ContractVersion).where(ContractVersion.contract_pk == contract.id, ContractVersion.version_number == number))

    def versions(self, contract: Contract) -> list[ContractVersion]:
        return list(self.s.scalars(select(ContractVersion).where(ContractVersion.contract_pk == contract.id).order_by(ContractVersion.version_number)))

    def create_version(self, contract: Contract, *, number: int, source_id: uuid.UUID, extraction_id: uuid.UUID,
                       backend_ref: str | None, proposal_id: uuid.UUID | None, effective: date | None,
                       approved_at: datetime | None) -> ContractVersion:
        v = ContractVersion(id=uuid.uuid4(), contract_pk=contract.id, version_number=number, source_document_id=source_id,
                            extraction_id=extraction_id, backend_version_ref=backend_ref, amendment_proposal_id=proposal_id,
                            effective_date=effective, approved_at=approved_at)
        self.s.add(v)
        self.s.flush()
        return v

    def save_analysis(self, version: ContractVersion, r: ContractAnalysisResult) -> dict[str, uuid.UUID]:
        """Persist the snapshot and the normalized facts. Returns clause_key -> row id."""
        a = ContractAnalysisRow(
            id=uuid.UUID(r.analysis_id), contract_version_id=version.id, analysis_mode=r.quality.analysis_mode,
            llm_model=r.quality.llm_model, summary=r.summary, contract_type=r.metadata.contract_type.value,
            contract_value=r.metadata.contract_value, currency=r.metadata.currency, result=r.model_dump(mode="json"),
        )
        self.s.add(a)
        self.s.flush()
        ids: dict[str, uuid.UUID] = {}
        for ordinal, c in enumerate(r.clauses):
            cid = uuid.uuid4()
            ids[c.clause_id] = cid
            self.s.add(ClauseRow(
                id=cid, analysis_id=a.id, contract_version_id=version.id, clause_key=c.clause_id, number=c.number,
                heading=c.heading, category=c.category.value, secondary_categories=[x.value for x in c.secondary_categories],
                parent_number=c.parent_number, text=c.text, page_start=c.page_start, page_end=c.page_end,
                char_start=c.char_start, char_end=c.char_end, ordinal=ordinal, confidence=c.classification_confidence,
            ))
        self.s.flush()
        for p in r.parties:
            self.s.add(PartyRow(analysis_id=a.id, name=p.name, role=p.role, defined_as=p.defined_as, confidence=p.confidence))
        for o in r.obligations:
            self.s.add(ObligationRow(analysis_id=a.id, clause_id=ids.get(o.clause_id or ""), party_role=o.party_role,
                                     description=o.description, due=o.due, confidence=o.confidence, evidence=_ev(o.evidence)))
        for d in r.deadlines:
            self.s.add(DeadlineRow(analysis_id=a.id, clause_id=ids.get(d.clause_id or ""), description=d.description, kind=d.kind,
                                   due_date=d.due_date, relative_days=d.relative_days, confidence=d.confidence, evidence=_ev(d.evidence)))
        for t in r.financial_terms:
            self.s.add(FinancialTermRow(analysis_id=a.id, clause_id=ids.get(t.clause_id or ""), term_type=t.term_type,
                                        description=t.description, amount=t.amount, currency=t.currency, percentage=t.percentage,
                                        confidence=t.confidence, evidence=_ev(t.evidence)))
        for f in r.risks:
            self.s.add(RiskFindingRow(analysis_id=a.id, risk_key=f.risk_id, category=f.category.value, severity=f.severity.value,
                                      title=f.title, description=f.description, recommendation=f.recommendation,
                                      clause_keys=f.clause_ids, detected_by=f.detected_by.value, confidence=f.confidence,
                                      evidence=_ev(f.evidence)))
        self.s.flush()
        return ids

    def latest_analysis(self, version: ContractVersion) -> ContractAnalysisResult | None:
        row = self.s.scalar(select(ContractAnalysisRow).where(ContractAnalysisRow.contract_version_id == version.id)
                            .order_by(ContractAnalysisRow.created_at.desc()).limit(1))
        return ContractAnalysisResult.model_validate(row.result) if row else None

    def clause_ids(self, version: ContractVersion) -> dict[str, uuid.UUID]:
        analysis = self.s.scalar(select(ContractAnalysisRow.id).where(ContractAnalysisRow.contract_version_id == version.id)
                                 .order_by(ContractAnalysisRow.created_at.desc()).limit(1))
        rows = self.s.execute(select(ClauseRow.clause_key, ClauseRow.id).where(ClauseRow.analysis_id == analysis)).all()
        return {k: i for k, i in rows}

    def version_count(self, contract: Contract) -> int:
        return self.s.scalar(select(func.count()).select_from(ContractVersion).where(ContractVersion.contract_pk == contract.id)) or 0
