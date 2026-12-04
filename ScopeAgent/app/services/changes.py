"""Contract Updater (application service)."""

from __future__ import annotations

import uuid

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.changes.amendment import AmendmentGenerator
from app.changes.comparison import ComparisonEngine
from app.changes.context import ContractContext, QuotationLine
from app.changes.intent import IntentExtractor
from app.changes.pipeline import detect_contradictions
from app.core.config import get_settings
from app.core.exceptions import ConflictError, NotFoundError
from app.core.security import Permission, RequestContext
from app.domain.changes import (
    ApprovalDecision,
    ChangeProposalSet,
    ChangeRequest,
    ClassifiedStatement,
    StatementType,
)
from app.domain.common import Evidence, Money
from app.domain.documents import SourceType
from app.persistence.models import Contract, ContractVersion, Extraction
from app.persistence.repositories.amendments import AmendmentRepository
from app.persistence.repositories.contracts import ContractRepository
from app.persistence.repositories.documents import DocumentRepository
from app.persistence.repositories.intel import ConversationRepository, FinancialRepository
from app.providers.registry import get_llm
from app.retrieval.indexer import ChunkSpec, Indexer
from app.retrieval.search import HybridRetriever
from app.schemas.contracts import CompareChangesRequest, CompareChangesResponse, DecisionRequest, ProposeChangesRequest
from app.services.inputs import normalize


class ChangeService:
    def __init__(self, session: Session) -> None:
        self.s = session
        self.contracts = ContractRepository(session)
        self.docs = DocumentRepository(session)
        self.amendments = AmendmentRepository(session)

    # ------------------------------------------------------------ context
    def load_context(self, ctx: RequestContext, contract_id: str, base_version: int | None) -> tuple[Contract, ContractVersion, ContractContext]:
        ctx.require(Permission.CONTRACTS_READ)
        contract = self.contracts.get(ctx, contract_id)
        latest = self.contracts.latest_version(contract)
        if latest is None:
            raise NotFoundError("The contract has no analysed version yet.", details={"contract_id": contract_id})
        if base_version is not None and base_version != latest.version_number:
            raise ConflictError(
                f"Version {base_version} is not the latest approved version ({latest.version_number}). Changes must be proposed against the latest version.",
                details={"latest_version": latest.version_number},
            )
        analysis = self.contracts.latest_analysis(latest)
        assert analysis is not None
        cctx = ContractContext(
            contract_id=contract_id, version_number=latest.version_number, source_id=str(latest.source_document_id), analysis=analysis,
            pending_clause_ids=self.amendments.pending_clause_keys(contract, latest),
            significant_change_ratio=get_settings().significant_change_ratio,
        )
        if ctx.has(Permission.FINANCIALS_READ):  # enforced before anything reaches the engine
            cctx.quotation_lines = self._quotation_lines(ctx, contract)
        return contract, latest, cctx

    def _quotation_lines(self, ctx: RequestContext, contract: Contract) -> list[QuotationLine]:
        rows = FinancialRepository(self.s).visible_lines(ctx, contract.id, "quotation")
        texts: dict[uuid.UUID, str] = {}
        out = []
        newest_doc = rows[0][1].id if rows else None
        for line, fdoc, src in rows:
            if fdoc.id != newest_doc:  # only the latest quotation is current
                continue
            if src.id not in texts:
                texts[src.id] = self.s.scalar(select(Extraction.text).where(Extraction.source_document_id == src.id)) or ""
            quote = texts[src.id][line.char_start:line.char_end] if line.char_start is not None else line.description
            label = f"Quotation {fdoc.document_number}" if fdoc.document_number else "Latest quotation"
            out.append(QuotationLine(
                description=line.description, amount=line.amount, currency=fdoc.currency, document_label=label,
                evidence=Evidence(source_id=str(src.id), source_type="quotation", external_ref=src.external_ref, quote=quote,
                                  char_start=line.char_start, char_end=line.char_end, page_number=line.page_number, validated=True),
            ))
        return out

    # ------------------------------------------------------------ propose
    def propose(self, ctx: RequestContext, req: ProposeChangesRequest) -> ChangeProposalSet:
        ctx.require(Permission.CONTRACTS_PROPOSE_CHANGES)
        contract, version, cctx = self.load_context(ctx, req.contract_id, req.base_version_number)
        new_input = req.input is not None
        if new_input:
            doc = normalize(req.input)  # type: ignore[arg-type]
            src, _ = self.docs.create(
                ctx, doc, source_type=req.source_type.value, contract_id=req.contract_id, external_ref=req.external_ref,
                storage_key=req.input.storage_key, visibility=req.visibility, owner_party_role=req.owner_party_role,  # type: ignore[union-attr]
            )
            source_type = req.source_type
        else:
            src = self.docs.get_source(ctx, req.source_id or "")
            if src.contract_id not in (None, req.contract_id):
                raise ConflictError("The source belongs to a different contract.")
            doc = self.docs.load_document(src)
            source_type = SourceType(src.source_type)

        parsed = IntentExtractor().extract(doc, str(src.id), source_type.value)
        detect_contradictions(parsed, cctx)
        requests = [r for p in parsed for r in p.requests]
        retriever = HybridRetriever(self.s)
        for r in requests:
            cctx.retrieval_scores[r.request_id] = retriever.clause_scores(ctx, r.target, version.id)
        engine = ComparisonEngine(cctx)
        outcomes = [engine.compare(r) for r in requests]
        proposal_id = str(uuid.uuid4())
        mode = "deterministic+llm" if get_llm().available else "deterministic"
        ps = AmendmentGenerator(cctx).build(outcomes, [p.statement for p in parsed], str(src.id), mode, proposal_id)

        if new_input and source_type.domain == "conversation":
            ConversationRepository(self.s).save_statements(ctx, contract.id, src, [p.statement for p in parsed])
        row = self.amendments.save(ctx, contract, version, ps, src.id, self.contracts.clause_ids(version))
        Indexer(self.s).index(ctx, [
            ChunkSpec(domain="amendment", source_document_id=src.id, source_type=source_type.value,
                      text=f"{ch.summary}\nProposed clause text: {ch.consolidated_clause_text or ch.proposed_clause_text or 'n/a'}",
                      header=f"Proposed change to clause {ch.original_clause_number}", contract_pk=contract.id,
                      contract_version_id=version.id, proposal_id=row.id, visibility=src.visibility, owner_party_role=src.owner_party_role,
                      metadata={"change_id": ch.change_id, "clause_key": ch.original_clause_id, "change_type": ch.change_type.value})
            for ch in ps.changes
        ])
        return ps

    # ------------------------------------------------------------ compare
    def compare(self, ctx: RequestContext, req: CompareChangesRequest) -> CompareChangesResponse:
        ctx.require(Permission.CONTRACTS_READ)
        _, version, cctx = self.load_context(ctx, req.contract_id, req.base_version_number)
        statements: list[ClassifiedStatement] = []
        if req.text:
            from app.schemas.contracts import DocumentInput

            doc = normalize(DocumentInput(text=req.text))
            parsed = IntentExtractor().extract(doc, "inline", "message")
            detect_contradictions(parsed, cctx)
            statements = [p.statement for p in parsed]
            requests = [r for p in parsed for r in p.requests]
        else:
            requests = []
            for i, c in enumerate(req.changes or [], start=1):
                ev = Evidence(source_id="request", source_type="structured_change", quote=c.target, validated=False)
                requests.append(ChangeRequest(
                    request_id=f"rq-{i:03d}", statement_id=f"st-{i:03d}", action=c.action, target=c.target, percent=c.percent,
                    amount=Money(amount=c.amount, currency=c.currency or cctx.analysis.metadata.currency or "USD") if c.amount is not None else None,
                    duration_days=c.duration_days, new_date=c.new_date, new_text=c.new_text, reason=c.reason,
                    requested_by=ctx.actor_user_id, evidence=[ev], confidence=0.95,
                ))
        retriever = HybridRetriever(self.s)
        for r in requests:
            cctx.retrieval_scores[r.request_id] = retriever.clause_scores(ctx, r.target, version.id)
        engine = ComparisonEngine(cctx)
        return CompareChangesResponse(contract_id=req.contract_id, base_version_number=version.version_number,
                                      statements=statements, comparisons=[engine.compare(r).comparison for r in requests])

    # -------------------------------------------------------- list/decide
    def list(self, ctx: RequestContext, contract_id: str, status: str | None) -> list[ChangeProposalSet]:
        ctx.require(Permission.AMENDMENTS_READ)
        contract = self.contracts.get(ctx, contract_id)
        return [self.amendments.to_domain(r) for r in self.amendments.list(ctx, contract, status)]

    def decide(self, ctx: RequestContext, proposal_id: str, req: DecisionRequest) -> ChangeProposalSet:
        ctx.require(Permission.AMENDMENTS_RECORD_DECISION)
        row = self.amendments.get(ctx, proposal_id)
        self.amendments.record_decision(ctx, row, ApprovalDecision(**req.model_dump()))
        return self.amendments.to_domain(row)


_ = StatementType
