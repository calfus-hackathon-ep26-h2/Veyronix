"""Hybrid search: pgvector cosine + PostgreSQL full-text, fused with RRF.

Mandatory relational filters are applied inside both SQL queries - tenant,
workspace, contract, domain, permitted versions and party visibility - so a
result the actor may not see is never fetched, let alone ranked or sent to an
LLM. Queries are fully parameterised; no model output ever becomes SQL.
"""

from __future__ import annotations

import re
import uuid
from dataclasses import dataclass

from sqlalchemy import and_, func, literal, or_, select
from sqlalchemy.orm import Session

from app.core.security import RequestContext
from app.domain.retrieval import DataDomain, EvidenceItem
from app.persistence.models import Chunk, ClauseRow, ContractVersion, SourceDocument
from app.providers.embeddings import _STOP
from app.providers.registry import get_embedder

RRF_K = 60
CANDIDATES = 25


@dataclass
class SearchScope:
    contract_pk: uuid.UUID | None = None
    version_ids: list[uuid.UUID] | None = None  # contract-domain filter (version-aware retrieval)


def chunk_quote(chunk: Chunk) -> str | None:
    """The verbatim source span of a chunk: its text without the context header."""
    if chunk.char_start is None or chunk.char_end is None:
        return None
    return chunk.text[-(chunk.char_end - chunk.char_start):]


#: Everyday wording -> the terms contracts use. Deterministic query expansion
#: for the full-text leg (the vector leg handles paraphrase when a semantic
#: embedder is configured). Keys are matched as whole words or phrases.
CONTRACT_SYNONYMS: dict[str, tuple[str, ...]] = {
    "not included": ("excluded", "exclusions"),
    "excluded": ("exclusions",),
    "end": ("terminate", "termination"),
    "cancel": ("terminate", "termination"),
    "quit": ("terminate", "termination"),
    "guaranteed": ("warranty", "warrants"),
    "guarantee": ("warranty", "warrants"),
    "disagreement": ("dispute", "arbitration"),
    "disagreements": ("dispute", "disputes", "arbitration"),
    "settled": ("resolve", "resolved"),
    "late": ("delay", "liquidated", "damages", "deadline"),
    "finish": ("completion",),
    "finishes": ("completion",),
    "sign off": ("approval", "signed"),
    "cost": ("price",),
    "pay": ("payment", "invoice"),
    "paid": ("payment", "invoice"),
    "law": ("governed", "laws"),
}


def expand_terms(text: str) -> list[str]:
    q = text.lower()
    extra: list[str] = []
    for phrase, terms in CONTRACT_SYNONYMS.items():
        if re.search(rf"\b{re.escape(phrase)}\b", q):
            extra.extend(terms)
    return extra


def fts_query(text: str) -> str | None:
    """OR-query of plain words plus contract synonyms; only [a-z0-9] reaches to_tsquery."""
    words = [w for w in re.findall(r"[a-z0-9]+", text.lower()) if w not in _STOP and len(w) > 2]
    words = list(dict.fromkeys(words + expand_terms(text)))[:32]
    return " | ".join(words) if words else None


class HybridRetriever:
    def __init__(self, session: Session) -> None:
        self.s = session

    def _filters(self, ctx: RequestContext, domain: DataDomain, scope: SearchScope) -> list:  # type: ignore[type-arg]
        f = [
            Chunk.tenant_id == ctx.tenant_id,
            Chunk.workspace_id == ctx.workspace_id,
            Chunk.domain == domain.value,
            or_(Chunk.visibility == "shared", Chunk.owner_party_role.in_(ctx.visible_party_roles)),
        ]
        if scope.contract_pk is not None:
            f.append(Chunk.contract_pk == scope.contract_pk)
        if domain is DataDomain.CONTRACT and scope.version_ids is not None:
            f.append(Chunk.contract_version_id.in_(scope.version_ids or [uuid.uuid4()]))
        return f

    def search(self, ctx: RequestContext, query: str, domains: list[DataDomain], scope: SearchScope,
               k_per_domain: int = 5) -> list[EvidenceItem]:
        vector = get_embedder().embed([query])[0]
        tsq_text = fts_query(query)
        results: list[EvidenceItem] = []
        for domain in domains:
            filters = self._filters(ctx, domain, scope)
            vec_rows = self.s.execute(
                select(Chunk.id, Chunk.embedding.cosine_distance(vector).label("d")).where(*filters)
                .order_by("d").limit(CANDIDATES)
            ).all()
            fts_rows = []
            if tsq_text:
                tsq = func.to_tsquery("english", tsq_text)
                fts_rows = self.s.execute(
                    select(Chunk.id, func.ts_rank_cd(Chunk.tsv, tsq).label("r")).where(*filters, Chunk.tsv.op("@@")(tsq))
                    .order_by(func.ts_rank_cd(Chunk.tsv, tsq).desc()).limit(CANDIDATES)
                ).all()
            scores: dict[uuid.UUID, dict[str, float]] = {}
            for rank, (cid, dist) in enumerate(vec_rows, start=1):
                scores.setdefault(cid, {})["vector_similarity"] = round(1 - float(dist), 4)
                scores[cid]["rrf_vector"] = 1 / (RRF_K + rank)
            for rank, (cid, r) in enumerate(fts_rows, start=1):
                scores.setdefault(cid, {})["fts_rank"] = round(float(r), 4)
                scores[cid]["rrf_fts"] = 1 / (RRF_K + rank)
            for parts in scores.values():
                # A chunk must show *some* lexical or semantic relevance to count.
                parts["rrf"] = parts.get("rrf_vector", 0) + parts.get("rrf_fts", 0)
                if "fts_rank" not in parts and parts.get("vector_similarity", 0) < 0.15:
                    parts["rrf"] = 0
            top = sorted((c for c in scores if scores[c]["rrf"] > 0), key=lambda c: scores[c]["rrf"], reverse=True)[:k_per_domain]
            if not top:
                continue
            rows = self.s.execute(
                select(Chunk, ClauseRow.number, ContractVersion.version_number, SourceDocument.external_ref)
                .outerjoin(ClauseRow, Chunk.clause_id == ClauseRow.id)
                .outerjoin(ContractVersion, Chunk.contract_version_id == ContractVersion.id)
                .join(SourceDocument, Chunk.source_document_id == SourceDocument.id)
                .where(Chunk.id.in_(top))
            ).all()
            by_id = {r[0].id: r for r in rows}
            for cid in top:
                chunk, number, vnum, ext = by_id[cid]
                parts = scores[cid]
                results.append(EvidenceItem(
                    evidence_id=str(chunk.id), domain=domain, source_id=str(chunk.source_document_id), source_type=chunk.source_type,
                    external_ref=ext, text=chunk.text, quote=chunk_quote(chunk), char_start=chunk.char_start, char_end=chunk.char_end,
                    derived=chunk.char_start is None, score=round(parts["rrf"] * 1000, 3),
                    score_breakdown={k: v for k, v in parts.items() if not k.startswith("rrf_")},
                    page_number=chunk.page_number, clause_id=(chunk.metadata_ or {}).get("clause_key"), clause_number=number,
                    contract_version_number=vnum, start_ms=chunk.start_ms, speaker=chunk.speaker, created_at=chunk.created_at,
                ))
        return results

    def clause_scores(self, ctx: RequestContext, query: str, version_id: uuid.UUID) -> dict[str, float]:
        """Normalised hybrid scores per clause key within one version (feeds the clause matcher)."""
        hits = self.search(ctx, query, [DataDomain.CONTRACT], SearchScope(version_ids=[version_id]), k_per_domain=8)
        if not hits:
            return {}
        top = max(h.score for h in hits) or 1.0
        out: dict[str, float] = {}
        for h in hits:
            if h.clause_id:
                out[h.clause_id] = max(out.get(h.clause_id, 0.0), round(h.score / top, 3))
        return out


_ = (and_, literal)  # re-exported helpers kept for future filter composition
