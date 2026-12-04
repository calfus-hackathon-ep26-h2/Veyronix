"""Evidence-backed question answering over the contractual record (Flow D).

1. plan      - domains, versions and relational lookups (permission-filtered)
2. relate    - facts from known relationships (versions, proposals and their
               status, latest quotation lines, statements) - no similarity needed
3. search    - hybrid search inside each permitted domain for semantic discovery
4. answer    - extractive by default; with an LLM, a grounded answer whose
               citations and figures are validated against the evidence
"""

from __future__ import annotations

import re
import time
import uuid

from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.logging import get_logger
from app.core.security import Permission, RequestContext
from app.domain.retrieval import Citation, DataDomain, EvidenceItem, Fact, QueryAnswer, TemporalScope
from app.persistence.models import Chunk, ClauseRow, ContractVersion, FinancialDocument, LineItem, StatementRow
from app.persistence.repositories.amendments import AmendmentRepository
from app.persistence.repositories.contracts import ContractRepository
from app.providers.embeddings import tokenize
from app.providers.llm import wrap_untrusted
from app.providers.registry import get_llm
from app.retrieval.planner import RetrievalPlanner
from app.retrieval.search import HybridRetriever, SearchScope, chunk_quote

logger = get_logger(__name__)
_GENERIC = {"work", "item", "price", "cost", "term", "clause", "include", "includ"}


def _confident(hits: list[EvidenceItem], k: int, ratio: float = 0.6) -> list[EvidenceItem]:
    """Hits scoring within `ratio` of the best one (RRF scores are rank-based,
    so this keeps the clear leaders and drops the long tail)."""
    if not hits:
        return []
    best = max(h.score for h in hits)
    return [h for h in hits if h.score >= ratio * best][:k]


class _Sentence(BaseModel):
    text: str = Field(max_length=600)
    evidence_ids: list[str] = Field(min_length=1)


class _LLMAnswer(BaseModel):
    sentences: list[_Sentence] = Field(max_length=12)


class QueryService:
    def __init__(self, session: Session) -> None:
        self.s = session
        self.contracts = ContractRepository(session)

    def answer(self, ctx: RequestContext, contract_id: str, question: str, k: int = 5) -> QueryAnswer:
        started = time.perf_counter()
        ctx.require(Permission.CONTRACTS_READ)
        plan = RetrievalPlanner().plan(question, ctx)
        contract = self.contracts.get(ctx, contract_id)
        versions = self.contracts.versions(contract)
        if plan.temporal_scope is TemporalScope.SPECIFIC_VERSION:
            chosen = [v for v in versions if v.version_number == plan.version_number]
        elif plan.temporal_scope is TemporalScope.ALL_VERSIONS:
            chosen = versions
        else:
            chosen = versions[-1:]
        terms = {t for t in plan.key_terms if t not in _GENERIC} or set(plan.key_terms)

        searched = HybridRetriever(self.s).search(ctx, question, plan.domains,
                                                  SearchScope(contract_pk=contract.id, version_ids=[v.id for v in chosen]), k)
        contract_hits = _confident([e for e in searched if e.domain is DataDomain.CONTRACT and e.clause_id], k)

        facts: list[Fact] = []
        relational: dict[str, EvidenceItem] = {}
        if versions:
            latest = versions[-1]
            facts.append(Fact(kind="version", statement=f"The latest approved version is version {latest.version_number}"
                              + (f", created from proposal {str(latest.amendment_proposal_id)[:8]}." if latest.amendment_proposal_id else ".")))
        facts += self._contract_facts(ctx, chosen, contract_hits, relational)
        # Relational facts come from the domains the question names; the other
        # readable domains are still searched, for discovery.
        if DataDomain.AMENDMENT in plan.named_domains:
            facts += self._amendment_facts(ctx, contract, versions, terms, relational)
        if DataDomain.FINANCIAL in plan.named_domains:
            facts += self._financial_facts(ctx, contract, terms, relational)
        if DataDomain.CONVERSATION in plan.named_domains:
            facts += self._conversation_facts(ctx, contract, terms, relational)

        others = [e for e in searched if e.domain is not DataDomain.CONTRACT and e.evidence_id not in relational]
        evidence = list(relational.values()) + others
        answer, mode, citations, unsupported = self._compose(question, facts, evidence)
        return QueryAnswer(answer=answer, answer_mode=mode, facts=facts, evidence=evidence, citations=citations,
                           unsupported_claims=unsupported, plan=plan, latency_ms=round((time.perf_counter() - started) * 1000, 1))

    # ----------------------------------------------------------- relations
    def _visible(self, ctx: RequestContext):  # type: ignore[no-untyped-def]
        return (Chunk.tenant_id == ctx.tenant_id, Chunk.workspace_id == ctx.workspace_id,
                (Chunk.visibility == "shared") | (Chunk.owner_party_role.in_(ctx.visible_party_roles)))

    def _chunk_item(self, chunk: Chunk, domain: DataDomain, **kw) -> EvidenceItem:  # type: ignore[no-untyped-def]
        return EvidenceItem(evidence_id=str(chunk.id), domain=domain, source_id=str(chunk.source_document_id), source_type=chunk.source_type,
                            text=chunk.text, quote=chunk_quote(chunk), char_start=chunk.char_start, char_end=chunk.char_end,
                            derived=chunk.char_start is None,
                            score=1000.0, score_breakdown={"relational": 1.0}, page_number=chunk.page_number,
                            clause_id=(chunk.metadata_ or {}).get("clause_key"), start_ms=chunk.start_ms, speaker=chunk.speaker,
                            created_at=chunk.created_at, **kw)

    @staticmethod
    def _hits(text: str, terms: set[str]) -> bool:
        return bool(terms & set(tokenize(text)))

    def _contract_facts(self, ctx, versions: list[ContractVersion], hits: list[EvidenceItem], out) -> list[Fact]:  # type: ignore[no-untyped-def]
        """Clauses in hybrid-search rank order. When several versions are in
        scope, each ranked clause is followed across versions by its stable
        clause key (relationship traversal), so history reads in order."""
        keys = list(dict.fromkeys(h.clause_id for h in hits if h.clause_id))
        if not keys:
            return []
        rows = self.s.execute(
            select(ClauseRow, Chunk, ContractVersion.version_number)
            .join(Chunk, Chunk.clause_id == ClauseRow.id)
            .join(ContractVersion, ClauseRow.contract_version_id == ContractVersion.id)
            .where(ClauseRow.contract_version_id.in_([v.id for v in versions]), ClauseRow.clause_key.in_(keys), *self._visible(ctx))
        ).all()
        rows.sort(key=lambda r: (keys.index(r[0].clause_key), r[2], r[1].chunk_index))
        facts, seen = [], set()
        for clause, chunk, vnum in rows:
            if clause.id in seen:
                continue  # first chunk of a long clause is enough for the fact
            seen.add(clause.id)
            verb = "excludes" if clause.category == "exclusions" else "states"
            facts.append(Fact(kind="contract_clause", statement=f"Version {vnum}, clause {clause.number} {verb}: \"{clause.text[:220]}\"",
                              evidence_ids=[str(chunk.id)]))
            out[str(chunk.id)] = self._chunk_item(chunk, DataDomain.CONTRACT, clause_number=clause.number, contract_version_number=vnum)
        return facts

    def _amendment_facts(self, ctx, contract, versions, terms, out) -> list[Fact]:  # type: ignore[no-untyped-def]
        facts = []
        implemented = {v.amendment_proposal_id: v.version_number for v in versions if v.amendment_proposal_id}
        for p in AmendmentRepository(self.s).list(ctx, contract):
            relevant = [c for c in p.result.get("changes", []) if self._hits(c.get("summary", "") + " " + (c.get("proposed_clause_text") or ""), terms)]
            if not relevant:
                continue
            chunks = self.s.scalars(select(Chunk).where(Chunk.proposal_id == p.id, *self._visible(ctx))).all()
            ids = []
            for ch in chunks:
                out[str(ch.id)] = self._chunk_item(ch, DataDomain.AMENDMENT)
                ids.append(str(ch.id))
            where = f" and was implemented in version {implemented[p.id]}" if p.id in implemented else ""
            summaries = "; ".join(c["summary"] for c in relevant[:3])
            facts.append(Fact(kind="amendment", statement=f"Proposal {str(p.id)[:8]} is {p.status}{where}: {summaries}", evidence_ids=ids))
        return facts

    def _financial_facts(self, ctx, contract, terms, out) -> list[Fact]:  # type: ignore[no-untyped-def]
        latest = self.s.scalar(select(FinancialDocument).where(
            FinancialDocument.tenant_id == ctx.tenant_id, FinancialDocument.workspace_id == ctx.workspace_id,
            FinancialDocument.contract_pk == contract.id).order_by(FinancialDocument.created_at.desc()).limit(1))
        if latest is None:
            return []
        chunks = {c.metadata_.get("line_no"): c for c in self.s.scalars(select(Chunk).where(
            Chunk.financial_document_id == latest.id, *self._visible(ctx)))}
        if not chunks:
            return []  # the latest financial document is private to the other party
        label = f"{latest.doc_type.capitalize()} {latest.document_number or ''}".strip()
        facts, matched = [], False
        for line in self.s.scalars(select(LineItem).where(LineItem.financial_document_id == latest.id).order_by(LineItem.line_no)):
            if self._hits(line.description, terms) and line.line_no in chunks:
                ch = chunks[line.line_no]
                out[str(ch.id)] = self._chunk_item(ch, DataDomain.FINANCIAL)
                facts.append(Fact(kind="financial", statement=f"The latest {label} includes \"{line.description}\" at {line.amount:,.2f} {latest.currency or ''}".strip() + ".",
                                  evidence_ids=[str(ch.id)]))
                matched = True
        if not matched:
            facts.append(Fact(kind="financial", statement=f"The latest {label} has no line item matching the question."))
        return facts

    def _conversation_facts(self, ctx, contract, terms, out) -> list[Fact]:  # type: ignore[no-untyped-def]
        facts = []
        rows = self.s.execute(select(StatementRow, Chunk).join(Chunk, Chunk.statement_id == StatementRow.id)
                              .where(StatementRow.contract_pk == contract.id, StatementRow.statement_type == "proposed_amendment", *self._visible(ctx))).all()
        for st, ch in rows:
            if self._hits(st.text, terms):
                out[str(ch.id)] = self._chunk_item(ch, DataDomain.CONVERSATION)
                facts.append(Fact(kind="conversation", statement=f"{st.speaker or 'A participant'} requested in a {ch.source_type.replace('_', ' ')}: \"{st.text}\"",
                                  evidence_ids=[str(ch.id)]))
        return facts

    # ------------------------------------------------------------- answer
    def _compose(self, question, facts, evidence):  # type: ignore[no-untyped-def]
        label = {e.evidence_id: f"E{i}" for i, e in enumerate(evidence, start=1)}
        llm = get_llm()
        if llm.available and evidence:
            try:
                return self._llm_answer(question, facts, evidence, label)
            except Exception as exc:
                logger.warning("LLM answer failed; using extractive answer", extra={"error": str(exc)[:200]})
        lines = []
        for f in facts:
            refs = " ".join(f"[{label[i]}]" for i in f.evidence_ids if i in label)
            lines.append(f"- {f.statement}{(' ' + refs) if refs else ''}")
        if not lines:
            lines.append("- No relevant records were found that you are permitted to see.")
        answer = "What the records show:\n" + "\n".join(lines)
        cited = {i for f in facts for i in f.evidence_ids}
        return answer, "extractive", [Citation(evidence_id=i, valid=i in label) for i in sorted(cited)], []

    def _llm_answer(self, question, facts, evidence, label):  # type: ignore[no-untyped-def]
        ev_block = "\n\n".join(wrap_untrusted(e.evidence_id, e.text, e.domain.value) for e in evidence[:20])
        fact_block = "\n".join(f"- {f.statement} (evidence: {', '.join(f.evidence_ids) or 'relational'})" for f in facts)
        result = get_llm().complete_json(
            system="Answer the question about a contract using ONLY the facts and evidence. Each sentence must cite evidence ids. "
                   "If the evidence does not answer the question, say so.",
            user=f"Question: {question}\n\nEstablished facts:\n{fact_block}\n\nEvidence:\n{ev_block}", schema=_LLMAnswer, purpose="qa")
        by_id = {e.evidence_id: e for e in evidence}
        kept, unsupported, citations = [], [], []
        for s in result.sentences:
            valid_ids = [i for i in s.evidence_ids if i in by_id]
            cited_text = " ".join(by_id[i].text for i in valid_ids) + " " + " ".join(f.statement for f in facts)
            numbers_ok = all(n.replace(",", "") in cited_text.replace(",", "") for n in re.findall(r"\d[\d,]*(?:\.\d+)?", s.text))
            citations += [Citation(evidence_id=i, valid=i in by_id) for i in s.evidence_ids]
            if valid_ids and numbers_ok:
                kept.append(f"{s.text} " + " ".join(f"[{label[i]}]" for i in valid_ids))
            else:
                unsupported.append(s.text)
        return " ".join(kept) or "The available evidence does not answer the question.", "llm_grounded", citations, unsupported


_ = uuid
