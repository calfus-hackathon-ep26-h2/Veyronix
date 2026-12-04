"""Chunking strategy and indexing.

Chunks follow the natural unit of each domain rather than fixed windows:

* contract     - one chunk per clause (long clauses split with overlap)
* conversation - one chunk per classified statement (non-contractual skipped)
* financial    - one chunk per line item + one totals chunk
* amendment    - one chunk per proposed change

Every chunk stores its source id and all known relationship ids (contract,
version, clause, statement, financial document, proposal), so retrieval can join
to the relational stores instead of rediscovering relationships by similarity.
The embedded text carries a short context header ("Clause 4.2 - Contract
Price And Payment") so short clauses keep their topic.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from typing import Any

from sqlalchemy.orm import Session

from app.core.security import RequestContext
from app.persistence.models import Chunk
from app.providers.registry import get_embedder

MAX_CHARS = 1500
OVERLAP = 200


@dataclass
class ChunkSpec:
    domain: str
    source_document_id: uuid.UUID
    source_type: str
    text: str
    header: str = ""
    contract_pk: uuid.UUID | None = None
    contract_version_id: uuid.UUID | None = None
    clause_id: uuid.UUID | None = None
    financial_document_id: uuid.UUID | None = None
    statement_id: uuid.UUID | None = None
    proposal_id: uuid.UUID | None = None
    page_number: int | None = None
    start_ms: int | None = None
    speaker: str | None = None
    char_start: int | None = None
    char_end: int | None = None
    visibility: str = "shared"
    owner_party_role: str | None = None
    metadata: dict[str, Any] = field(default_factory=dict)


def split_long(text: str) -> list[tuple[int, str]]:
    if len(text) <= MAX_CHARS:
        return [(0, text)]
    out, start = [], 0
    while start < len(text):
        end = min(len(text), start + MAX_CHARS)
        if end < len(text):
            cut = text.rfind(". ", start + MAX_CHARS // 2, end)
            end = cut + 1 if cut != -1 else end
        out.append((start, text[start:end]))
        if end >= len(text):
            break
        start = max(end - OVERLAP, start + 1)
    return out


class Indexer:
    def __init__(self, session: Session) -> None:
        self.s = session

    def index(self, ctx: RequestContext, specs: list[ChunkSpec]) -> int:
        if not specs:
            return 0
        embedder = get_embedder()
        rows: list[tuple[ChunkSpec, int, str, int]] = []
        for spec in specs:
            for i, (offset, piece) in enumerate(split_long(spec.text)):
                rows.append((spec, i, piece, offset))
        vectors = embedder.embed([(r[0].header + "\n" + r[2]).strip() for r in rows])
        for (spec, i, piece, offset), vec in zip(rows, vectors):
            self.s.add(Chunk(
                id=uuid.uuid4(), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, domain=spec.domain,
                contract_pk=spec.contract_pk, contract_version_id=spec.contract_version_id,
                source_document_id=spec.source_document_id, source_type=spec.source_type, clause_id=spec.clause_id,
                financial_document_id=spec.financial_document_id, statement_id=spec.statement_id, proposal_id=spec.proposal_id,
                chunk_index=i, text=(spec.header + "\n" + piece).strip() if spec.header else piece,
                page_number=spec.page_number, start_ms=spec.start_ms, speaker=spec.speaker,
                char_start=(spec.char_start + offset) if spec.char_start is not None else None,
                char_end=(spec.char_start + offset + len(piece)) if spec.char_start is not None else None,
                visibility=spec.visibility, owner_party_role=spec.owner_party_role, embedding=vec,
                embedding_model=embedder.name, metadata_=spec.metadata,
            ))
        self.s.flush()
        return len(rows)
