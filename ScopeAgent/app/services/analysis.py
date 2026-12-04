"""Contract Analyzer (application service): versioning rules + persistence + indexing."""

from __future__ import annotations

import uuid

from sqlalchemy.orm import Session

from app.analysis.analyzer import ContractAnalyzer
from app.core.exceptions import ConflictError, NotFoundError
from app.core.logging import get_logger
from app.core.security import Permission, RequestContext
from app.domain.contract import ContractAnalysisResult
from app.domain.documents import SourceType, Visibility
from app.persistence.repositories.amendments import AmendmentRepository
from app.persistence.repositories.contracts import ContractRepository
from app.persistence.repositories.documents import DocumentRepository
from app.retrieval.indexer import ChunkSpec, Indexer
from app.schemas.contracts import AnalyzeContractRequest
from app.services.inputs import normalize

logger = get_logger(__name__)


class ContractAnalysisService:
    def __init__(self, session: Session) -> None:
        self.s = session
        self.contracts = ContractRepository(session)
        self.docs = DocumentRepository(session)
        self.amendments = AmendmentRepository(session)

    def analyze(self, ctx: RequestContext, req: AnalyzeContractRequest) -> ContractAnalysisResult:
        ctx.require(Permission.CONTRACTS_ANALYZE)
        contract = self.contracts.get_or_create(ctx, req.contract_id, req.title)
        latest = self.contracts.latest_version(contract)
        number = req.version.version_number
        expected = (latest.version_number + 1) if latest else 1
        if self.contracts.version(contract, number) is not None:
            raise ConflictError(
                f"Version {number} already exists and approved versions are immutable.",
                details={"latest_version": latest.version_number if latest else None},
            )
        if number != expected:
            raise ConflictError(f"Next version must be {expected}.", details={"expected_version": expected})

        proposal_uuid = None
        if number > 1:
            if not req.version.amendment_proposal_id:
                raise ConflictError("Versions after 1 must reference the approved amendment proposal they implement.")
            proposal = self.amendments.get(ctx, req.version.amendment_proposal_id)
            if proposal.contract_pk != contract.id:
                raise NotFoundError("Proposal not found for this contract.")
            if proposal.status != "approved":
                # Rejected or pending proposals can never become contract terms.
                raise ConflictError(f"Proposal is '{proposal.status}'; only approved proposals can produce a new version.",
                                    details={"proposal_status": proposal.status})
            if latest and proposal.base_version_id != latest.id:
                raise ConflictError("Proposal was based on an older version; it must be re-proposed against the latest version.")
            proposal_uuid = proposal.id
        elif req.version.amendment_proposal_id:
            raise ConflictError("Version 1 cannot reference an amendment proposal.")

        doc = normalize(req.document)
        src, extraction = self.docs.create(
            ctx, doc, source_type=SourceType.CONTRACT.value, contract_id=req.contract_id, external_ref=req.external_ref,
            storage_key=req.document.storage_key, visibility=Visibility.SHARED, owner_party_role=None,
        )
        version = self.contracts.create_version(
            contract, number=number, source_id=src.id, extraction_id=extraction.id, backend_ref=req.version.backend_version_ref,
            proposal_id=proposal_uuid, effective=req.version.effective_date, approved_at=req.version.approved_at,
        )
        result = ContractAnalyzer().analyze(doc, contract_id=req.contract_id, contract_version_id=str(version.id),
                                            version_number=number, source_id=str(src.id))
        clause_ids = self.contracts.save_analysis(version, result)
        specs = [
            ChunkSpec(domain="contract", source_document_id=src.id, source_type="contract", text=c.text,
                      header=f"Clause {c.number or c.clause_id} - {c.heading or c.category.value}",
                      contract_pk=contract.id, contract_version_id=version.id, clause_id=clause_ids[c.clause_id],
                      page_number=c.page_start, char_start=c.char_start, char_end=c.char_end,
                      metadata={"clause_key": c.clause_id, "category": c.category.value, "version_number": number})
            for c in result.clauses
        ]
        indexed = Indexer(self.s).index(ctx, specs)
        logger.info("Contract analysed", extra={"contract_id": req.contract_id, "version": number, "clauses": len(result.clauses),
                                                "risks": len(result.risks), "chunks": indexed})
        return result

    def get_analysis(self, ctx: RequestContext, contract_id: str, version_number: int | None) -> ContractAnalysisResult:
        ctx.require(Permission.CONTRACTS_READ)
        contract = self.contracts.get(ctx, contract_id)
        version = self.contracts.version(contract, version_number) if version_number else self.contracts.latest_version(contract)
        if version is None:
            raise NotFoundError("No analysed version found.", details={"contract_id": contract_id, "version": version_number})
        result = self.contracts.latest_analysis(version)
        if result is None:
            raise NotFoundError("Version has no analysis.")
        return result


_ = uuid
