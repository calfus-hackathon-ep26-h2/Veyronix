"""Conversation and financial intelligence stores."""

from __future__ import annotations

import uuid

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.security import RequestContext
from app.domain.changes import ClassifiedStatement
from app.persistence.models import Discrepancy, FinancialDocument, LineItem, SourceDocument, StatementRow


class ConversationRepository:
    def __init__(self, session: Session) -> None:
        self.s = session

    def save_statements(self, ctx: RequestContext, contract_pk: uuid.UUID | None, source: SourceDocument,
                        statements: list[ClassifiedStatement]) -> dict[str, uuid.UUID]:
        ids: dict[str, uuid.UUID] = {}
        for st in statements:
            ev = st.evidence[0] if st.evidence else None
            row = StatementRow(
                id=uuid.uuid4(), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, contract_pk=contract_pk,
                source_document_id=source.id, statement_key=st.statement_id, statement_type=st.statement_type.value,
                speaker=st.speaker, text=st.text, rationale=st.rationale, confidence=st.confidence,
                detected_by=st.detected_by.value, char_start=ev.char_start if ev else None, char_end=ev.char_end if ev else None,
                start_ms=ev.start_ms if ev else None,
            )
            self.s.add(row)
            ids[st.statement_id] = row.id
        self.s.flush()
        return ids


class FinancialRepository:
    def __init__(self, session: Session) -> None:
        self.s = session

    def save(self, ctx: RequestContext, contract_pk: uuid.UUID | None, source: SourceDocument, parsed) -> FinancialDocument:  # type: ignore[no-untyped-def]
        doc = FinancialDocument(
            id=uuid.uuid4(), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, contract_pk=contract_pk,
            source_document_id=source.id, doc_type=parsed.doc_type, document_number=parsed.document_number,
            issued_on=parsed.issued_on, currency=parsed.currency, subtotal=parsed.subtotal, tax_amount=parsed.tax,
            total_amount=parsed.total,
        )
        self.s.add(doc)
        self.s.flush()
        for i, line in enumerate(parsed.lines, start=1):
            line.row_id = uuid.uuid4()
            self.s.add(LineItem(id=line.row_id, financial_document_id=doc.id, line_no=i, description=line.description,
                                quantity=line.quantity, unit_price=line.unit_price, amount=line.amount,
                                page_number=line.page_number, char_start=line.char_start, char_end=line.char_end))
        self.s.flush()
        return doc

    def add_discrepancy(self, doc: FinancialDocument, version_id: uuid.UUID | None, kind: str, description: str,
                        line_item_id: uuid.UUID | None, evidence: list[dict]) -> None:
        self.s.add(Discrepancy(financial_document_id=doc.id, contract_version_id=version_id, line_item_id=line_item_id,
                               kind=kind, description=description, evidence=evidence))

    def visible_lines(self, ctx: RequestContext, contract_pk: uuid.UUID, doc_type: str | None = None):  # type: ignore[no-untyped-def]
        """Line items of financial documents this actor may see, newest document first."""
        q = (
            select(LineItem, FinancialDocument, SourceDocument)
            .join(FinancialDocument, LineItem.financial_document_id == FinancialDocument.id)
            .join(SourceDocument, FinancialDocument.source_document_id == SourceDocument.id)
            .where(
                FinancialDocument.tenant_id == ctx.tenant_id, FinancialDocument.workspace_id == ctx.workspace_id,
                FinancialDocument.contract_pk == contract_pk,
                (SourceDocument.visibility == "shared") | (SourceDocument.owner_party_role.in_(ctx.visible_party_roles)),
            )
            .order_by(FinancialDocument.created_at.desc(), LineItem.line_no)
        )
        if doc_type:
            q = q.where(FinancialDocument.doc_type == doc_type)
        return self.s.execute(q).all()
