"""Universal Input Processor (application service)."""

from __future__ import annotations

import base64
import re

from sqlalchemy.orm import Session

from app.analysis.financial import parse_financial
from app.changes.intent import IntentExtractor
from app.core.config import get_settings
from app.core.exceptions import ValidationError
from app.core.security import Permission, RequestContext
from app.domain.changes import StatementType
from app.domain.documents import InputType, NormalizedDocument, SourceType
from app.ingestion.base import RawInput, TranscriptTurn
from app.ingestion.detect import sniff
from app.ingestion.registry import default_registry
from app.persistence.models import Contract, SourceDocument
from app.persistence.repositories.contracts import ContractRepository
from app.persistence.repositories.documents import DocumentRepository
from app.persistence.repositories.intel import ConversationRepository, FinancialRepository
from app.providers.embeddings import tokenize
from app.retrieval.indexer import ChunkSpec, Indexer
from app.schemas.contracts import (
    DocumentInput,
    ExtractionSummary,
    FinancialSummary,
    ProcessInputRequest,
    ProcessInputResponse,
)
from app.storage import get_storage
from app.validation.injection import detect_injection

_registry = default_registry()


def decode_input(inp: DocumentInput) -> RawInput:
    if inp.text is not None:
        return RawInput(text=inp.text, filename=inp.filename, mime_type=inp.mime_type, declared_type=inp.declared_type)
    if inp.turns is not None:
        return RawInput(turns=[TranscriptTurn(t.speaker, t.text, t.start_ms, t.end_ms) for t in inp.turns],
                        filename=inp.filename, declared_type=InputType.TRANSCRIPT)
    if inp.content_base64 is not None:
        data = base64.b64decode(inp.content_base64)
    else:
        data = get_storage().get(inp.storage_key or "")
    if len(data) > get_settings().max_inline_payload_mb * 1024 * 1024:
        raise ValidationError("Input exceeds the maximum size.", details={"max_mb": get_settings().max_inline_payload_mb})
    return RawInput(content=data, filename=inp.filename, mime_type=inp.mime_type, declared_type=inp.declared_type)


def should_run_async(inp: DocumentInput) -> bool:
    """AUTO mode: audio, images and large inputs go to the job queue."""
    threshold = get_settings().async_threshold_bytes
    if inp.text is not None:
        return len(inp.text) >= threshold
    if inp.turns is not None:
        return False
    if inp.content_base64 is not None:
        head = base64.b64decode(inp.content_base64[:64])  # 64 base64 chars = 48 whole bytes
        size = len(inp.content_base64) * 3 // 4
    else:
        head, size = b"", 0
    kind = sniff(head, inp.filename, inp.mime_type) if head or inp.filename or inp.mime_type else inp.declared_type
    return kind in (InputType.AUDIO, InputType.IMAGE) or size >= threshold


def stash_for_job(ctx: RequestContext, inp: DocumentInput) -> DocumentInput:
    """Move inline bytes into object storage so the job payload stays small."""
    if inp.content_base64 is None:
        return inp
    data = base64.b64decode(inp.content_base64)
    suffix = ""
    if inp.filename and "." in inp.filename:
        suffix = "." + re.sub(r"[^a-z0-9]", "", inp.filename.rsplit(".", 1)[1].lower())[:8]
    key = get_storage().put_intake(ctx.tenant_id, data, suffix)
    return inp.model_copy(update={"content_base64": None, "storage_key": key})


def normalize(inp: DocumentInput) -> NormalizedDocument:
    return _registry.process(decode_input(inp))


class InputProcessingService:
    def __init__(self, session: Session) -> None:
        self.s = session
        self.docs = DocumentRepository(session)
        self.contracts = ContractRepository(session)
        self.indexer = Indexer(session)

    def process(self, ctx: RequestContext, req: ProcessInputRequest) -> ProcessInputResponse:
        ctx.require(Permission.INPUTS_PROCESS)
        contract = None
        if req.contract_id:
            ctx.require(Permission.CONTRACTS_READ)
            contract = self.contracts.get(ctx, req.contract_id)
        doc = normalize(req.input)
        src, _ = self.docs.create(
            ctx, doc, source_type=req.source_type.value, contract_id=req.contract_id, external_ref=req.external_ref,
            storage_key=req.input.storage_key, visibility=req.visibility, owner_party_role=req.owner_party_role,
            occurred_at=req.occurred_at,
        )
        return self.ingest_normalized(ctx, contract, src, doc, req.source_type)

    def ingest_normalized(self, ctx: RequestContext, contract: Contract | None, src: SourceDocument,
                          doc: NormalizedDocument, source_type: SourceType) -> ProcessInputResponse:
        statements, financial, chunks = [], None, 0
        domain = source_type.domain
        base = dict(source_document_id=src.id, source_type=source_type.value, contract_pk=contract.id if contract else None,
                    visibility=src.visibility, owner_party_role=src.owner_party_role)
        if domain == "conversation":
            parsed = IntentExtractor().extract(doc, str(src.id), source_type.value)
            statements = [p.statement for p in parsed]
            ids = ConversationRepository(self.s).save_statements(ctx, contract.id if contract else None, src, statements)
            specs = [
                ChunkSpec(domain="conversation", text=st.text, header=f"{source_type.value.replace('_', ' ')}"
                          + (f" - {st.speaker}" if st.speaker else ""), statement_id=ids[st.statement_id],
                          start_ms=st.evidence[0].start_ms, speaker=st.speaker, char_start=st.evidence[0].char_start,
                          char_end=st.evidence[0].char_end, metadata={"statement_type": st.statement_type.value}, **base)
                for st in statements if st.statement_type is not StatementType.NON_CONTRACTUAL
            ]
            chunks = self.indexer.index(ctx, specs)
        elif domain == "financial":
            financial, chunks = self._financial(ctx, contract, src, doc, source_type, base)
        else:
            specs = [ChunkSpec(domain="contract", text=seg.text, header=f"{source_type.value.replace('_', ' ')} {src.filename or ''}".strip(),
                               page_number=seg.page_number, char_start=seg.char_start, char_end=seg.char_end, **base)
                     for seg in doc.segments if len(seg.text) > 20]
            chunks = self.indexer.index(ctx, specs)
        return ProcessInputResponse(
            source_id=str(src.id), source_type=source_type, input_type=doc.input_type,
            contract_id=contract.contract_id if contract else None,
            extraction=ExtractionSummary(
                extractor=doc.extraction.extractor, confidence=doc.extraction.confidence, page_count=doc.extraction.page_count,
                duration_ms=doc.extraction.duration_ms, ocr_applied=doc.extraction.ocr_applied, warnings=doc.extraction.warnings,
                segment_count=len(doc.segments), character_count=len(doc.text),
            ),
            text_preview=doc.text[:500], statements=statements, financial=financial, indexed_chunks=chunks,
            security_flags=[f"instruction-like text: '{h.text}'" for h in detect_injection(doc.text)],
        )

    def _financial(self, ctx, contract, src, doc, source_type, base):  # type: ignore[no-untyped-def]
        parsed = parse_financial(doc, source_type.value)
        repo = FinancialRepository(self.s)
        fdoc = repo.save(ctx, contract.id if contract else None, src, parsed)
        discrepancies: list[str] = []
        version = self.contracts.latest_version(contract) if contract else None
        analysis = self.contracts.latest_analysis(version) if version else None
        if analysis:
            exclusions = [(e.summary, e) for e in analysis.key_terms.exclusions]
            scope_text = " ".join(t.summary for t in analysis.key_terms.scope_of_work) + " " + " ".join(
                t.description for t in analysis.financial_terms if t.term_type == "line_item")
            scope_tokens = set(tokenize(scope_text))
            for line in parsed.lines:
                lt = set(tokenize(line.description))
                hit = next((e for s, e in exclusions if set(tokenize(s)) and set(tokenize(s)) <= lt), None)
                if hit:
                    msg = f"'{line.description}' is quoted but '{hit.summary}' is excluded by clause {hit.evidence[0].clause_number} of version {version.version_number}."
                    repo.add_discrepancy(fdoc, version.id, "excluded_item_quoted", msg, line.row_id, [e.model_dump(mode="json") for e in hit.evidence])
                    discrepancies.append(msg)
                elif lt and len(lt & scope_tokens) / len(lt) < 0.3:
                    msg = f"'{line.description}' does not correspond to contracted scope in version {version.version_number}."
                    repo.add_discrepancy(fdoc, version.id, "not_in_contract_scope", msg, line.row_id, [])
                    discrepancies.append(msg)
        label = parsed.label
        specs = [ChunkSpec(domain="financial", text=doc.text[l.char_start:l.char_end], header=f"{label} line {i}",
                           financial_document_id=fdoc.id, page_number=l.page_number, char_start=l.char_start, char_end=l.char_end,
                           metadata={"line_no": i, "amount": str(l.amount) if l.amount is not None else None}, **base)
                 for i, l in enumerate(parsed.lines, start=1)]
        totals = f"{label}: subtotal {parsed.subtotal}, tax {parsed.tax}, total {parsed.total} {parsed.currency or ''}".strip()
        specs.append(ChunkSpec(domain="financial", text=totals, header=label, financial_document_id=fdoc.id, metadata={"kind": "totals"}, **base))
        chunks = self.indexer.index(ctx, specs)
        summary = FinancialSummary(
            doc_type=parsed.doc_type, document_number=parsed.document_number, currency=parsed.currency, subtotal=parsed.subtotal,
            tax=parsed.tax, total=parsed.total, discrepancies=discrepancies, warnings=parsed.warnings,
            line_items=[{"line_no": i, "description": l.description, "amount": str(l.amount) if l.amount is not None else None,
                         "currency": l.currency} for i, l in enumerate(parsed.lines, start=1)],
        )
        return summary, chunks

