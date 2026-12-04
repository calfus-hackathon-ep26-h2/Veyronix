from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.exceptions import NotFoundError
from app.core.security import RequestContext
from app.domain.documents import (
    ExtractionInfo,
    InputType,
    NormalizedDocument,
    Segment,
    SegmentKind,
    Visibility,
)
from app.persistence.models import Extraction, ExtractionSegment, SourceDocument


class DocumentRepository:
    def __init__(self, session: Session) -> None:
        self.s = session

    def create(
        self, ctx: RequestContext, doc: NormalizedDocument, *, source_type: str, contract_id: str | None,
        external_ref: str | None, storage_key: str | None, visibility: Visibility, owner_party_role: str | None,
        occurred_at: datetime | None = None,
    ) -> tuple[SourceDocument, Extraction]:
        src = SourceDocument(
            id=uuid.uuid4(), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, contract_id=contract_id,
            external_ref=external_ref, source_type=source_type, input_type=doc.input_type.value, filename=doc.filename,
            mime_type=doc.mime_type, byte_size=doc.byte_size, sha256=doc.sha256, storage_key=storage_key,
            visibility=visibility.value, owner_party_role=owner_party_role, uploaded_by=ctx.actor_user_id, occurred_at=occurred_at,
        )
        self.s.add(src)
        self.s.flush()
        ex = Extraction(
            id=uuid.uuid4(), source_document_id=src.id, extractor=doc.extraction.extractor,
            extractor_version=doc.extraction.extractor_version, confidence=doc.extraction.confidence,
            page_count=doc.extraction.page_count, duration_ms=doc.extraction.duration_ms, language=doc.extraction.language,
            ocr_applied=doc.extraction.ocr_applied, text=doc.text, warnings=doc.extraction.warnings,
            metadata_={"tables": [t.model_dump() for t in doc.tables], **doc.metadata},
        )
        self.s.add(ex)
        self.s.flush()
        self.s.add_all(
            ExtractionSegment(
                extraction_id=ex.id, seq=seg.seq, kind=seg.kind.value, text=seg.text, char_start=seg.char_start,
                char_end=seg.char_end, page_number=seg.page_number, start_ms=seg.start_ms, end_ms=seg.end_ms,
                speaker=seg.speaker, confidence=seg.confidence,
            )
            for seg in doc.segments
        )
        self.s.flush()
        return src, ex

    def get_source(self, ctx: RequestContext, source_id: uuid.UUID | str) -> SourceDocument:
        try:
            sid = uuid.UUID(str(source_id))
        except ValueError as exc:
            raise NotFoundError("Source not found.") from exc
        src = self.s.scalar(select(SourceDocument).where(
            SourceDocument.id == sid, SourceDocument.tenant_id == ctx.tenant_id, SourceDocument.workspace_id == ctx.workspace_id,
        ))
        if src is None:
            raise NotFoundError("Source not found.", details={"source_id": str(source_id)})
        if src.visibility == Visibility.PRIVATE.value and src.owner_party_role not in ctx.visible_party_roles:
            raise NotFoundError("Source not found.", details={"source_id": str(source_id)})  # do not reveal existence
        return src

    def load_document(self, source: SourceDocument) -> NormalizedDocument:
        ex = self.s.scalar(select(Extraction).where(Extraction.source_document_id == source.id).order_by(Extraction.created_at.desc()))
        if ex is None:
            raise NotFoundError("No extraction for source.")
        segs = self.s.scalars(select(ExtractionSegment).where(ExtractionSegment.extraction_id == ex.id).order_by(ExtractionSegment.seq)).all()
        return NormalizedDocument(
            input_type=InputType(source.input_type), mime_type=source.mime_type, filename=source.filename, sha256=source.sha256,
            byte_size=source.byte_size, text=ex.text,
            segments=[Segment(seq=s.seq, kind=SegmentKind(s.kind), text=s.text, char_start=s.char_start, char_end=s.char_end,
                              page_number=s.page_number, start_ms=s.start_ms, end_ms=s.end_ms, speaker=s.speaker, confidence=s.confidence)
                      for s in segs],
            extraction=ExtractionInfo(extractor=ex.extractor, extractor_version=ex.extractor_version, extracted_at=ex.created_at,
                                      confidence=ex.confidence, page_count=ex.page_count, duration_ms=ex.duration_ms,
                                      language=ex.language, ocr_applied=ex.ocr_applied, warnings=list(ex.warnings or [])),
        )

    def extraction_id(self, source: SourceDocument) -> uuid.UUID:
        return self.s.scalar(select(Extraction.id).where(Extraction.source_document_id == source.id).order_by(Extraction.created_at.desc()))
