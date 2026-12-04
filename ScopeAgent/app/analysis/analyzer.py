"""Contract Analyzer: NormalizedDocument -> ContractAnalysisResult.

Pipeline (each step independently testable):

1. segment       - clauses and sections with exact offsets
2. classify      - clause categories and contract type (keyword-weighted)
3. extract       - parties, values, deadlines, obligations, key terms
4. risk rules    - ambiguity, conflicts, missing protections, imbalance ...
5. LLM enrich    - optional; findings kept only if their quotes verify
6. assemble      - typed result with quality metrics
"""

from __future__ import annotations

import re
import uuid
from datetime import datetime, timezone

from pydantic import BaseModel, Field

from app.analysis.classification import classify_clause, classify_contract_type
from app.analysis.extractors import AnalyzedClause, Extractor, contract_value
from app.analysis.risks import RiskEngine, group_findings
from app.analysis.segmentation import clause_text, segment_document
from app.core.logging import get_logger
from app.domain.common import DetectedBy
from app.domain.contract import (
    AnalysisQuality,
    Clause,
    ContractAnalysisResult,
    ContractMetadata,
    RiskCategory,
    RiskFinding,
    Severity,
)
from app.domain.documents import NormalizedDocument
from app.providers.llm import LLMProvider, wrap_untrusted
from app.providers.registry import get_llm
from app.validation.evidence import verify_quote

logger = get_logger(__name__)


# --- LLM enrichment contract ------------------------------------------------
class _LLMRisk(BaseModel):
    category: RiskCategory
    severity: Severity
    title: str = Field(max_length=200)
    description: str = Field(max_length=1000)
    recommendation: str = Field(max_length=600)
    quotes: list[str] = Field(min_length=1, max_length=4, description="Verbatim quotes from the contract.")


class _LLMEnrichment(BaseModel):
    summary: str = Field(max_length=1500)
    additional_risks: list[_LLMRisk] = Field(default_factory=list, max_length=15)


_ENRICH_SYSTEM = (
    "You review contracts for a contract-management platform. You do not give legal advice. "
    "Given the clauses, write a plain-language summary (max 6 sentences) and list risks NOT already in "
    "the 'already_found' list: ambiguity, conflicting clauses, unbalanced responsibilities, unclear payment, "
    "financial risk. Every risk must include 1-4 verbatim quotes copied exactly from the contract. "
    "Do not invent clauses, numbers or dates."
)


class ContractAnalyzer:
    def __init__(self, llm: LLMProvider | None = None) -> None:
        self._llm = llm

    @property
    def llm(self) -> LLMProvider:
        return self._llm or get_llm()

    def analyze(
        self,
        doc: NormalizedDocument,
        *,
        contract_id: str,
        contract_version_id: str,
        version_number: int,
        source_id: str,
        use_llm: bool = True,
    ) -> ContractAnalysisResult:
        seg = segment_document(doc)
        analyzed: list[AnalyzedClause] = []
        for raw in seg.clauses:
            text = clause_text(doc, raw)
            cat, secondary, conf = classify_clause(raw.heading, text)
            analyzed.append(AnalyzedClause(raw, cat, secondary, conf, text))

        contract_type, type_conf = classify_contract_type(seg.title, doc.text)
        ex = Extractor(doc, analyzed, source_id)
        parties = ex.parties()
        effective_date, _ = ex.effective_date()
        terms = ex.financial_terms()
        deadlines = ex.deadlines()
        obligations = ex.obligations()
        key_terms = ex.key_terms()
        law, _ = ex.governing_law()
        value, currency = contract_value(terms)
        completion = next((d.due_date for d in deadlines if d.kind == "completion" and d.due_date), None)

        risks = RiskEngine(ex, contract_type).run(parties, terms, deadlines, obligations, effective_date)

        clauses = [
            Clause(
                clause_id=c.key, number=c.number, heading=c.raw.heading, category=c.category,
                secondary_categories=c.secondary, parent_number=c.raw.parent_number, text=c.text,
                page_start=c.raw.pages[0], page_end=c.raw.pages[1], char_start=c.raw.char_start,
                char_end=c.raw.char_end, classification_confidence=c.confidence,
            )
            for c in analyzed
        ]
        metadata = ContractMetadata(
            title=seg.title, contract_type=contract_type, contract_type_confidence=type_conf,
            effective_date=effective_date, completion_date=completion, currency=currency, contract_value=value,
            governing_law=law, page_count=doc.extraction.page_count, clause_count=len(clauses),
            word_count=len(doc.text.split()),
        )
        summary = self._summary(metadata, parties, risks, deadlines)

        quality = AnalysisQuality(
            analysis_mode="deterministic", extraction_confidence=doc.extraction.confidence,
            warnings=list(doc.extraction.warnings) + ([] if seg.numbered else ["No clause numbering detected; paragraph-level clauses used"]),
        )
        if use_llm and self.llm.available:
            summary, risks = self._enrich(doc, analyzed, risks, summary, source_id, quality)

        groups = group_findings(risks)
        all_evidence = [e for r in risks for e in r.evidence] + [e for p in parties for e in p.evidence] + \
            [e for t in terms for e in t.evidence] + [e for d in deadlines for e in d.evidence] + [e for o in obligations for e in o.evidence]
        quality.evidence_items = len(all_evidence)
        quality.evidence_validated = sum(1 for e in all_evidence if e.validated and doc.text[e.char_start:e.char_end] == e.quote)

        recommendations = list(dict.fromkeys(
            r.recommendation for r in sorted(risks, key=lambda r: ("high", "medium", "low").index(r.severity.value))
        ))
        return ContractAnalysisResult(
            analysis_id=str(uuid.uuid4()), contract_id=contract_id, contract_version_id=contract_version_id,
            version_number=version_number, source_id=source_id, summary=summary, metadata=metadata, parties=parties,
            clauses=clauses, obligations=obligations, deadlines=deadlines, financial_terms=terms, key_terms=key_terms,
            risks=risks, ambiguities=groups.get("ambiguities", []), missing_information=groups.get("missing_information", []),
            recommendations=recommendations, quality=quality, analyzed_at=datetime.now(timezone.utc),
        )

    # ------------------------------------------------------------------ parts
    @staticmethod
    def _summary(meta: ContractMetadata, parties, risks, deadlines) -> str:  # type: ignore[no-untyped-def]
        customer = next((p.name for p in parties if p.role == "customer"), "an unidentified customer")
        vendor = next((p.name for p in parties if p.role == "vendor"), "an unidentified vendor")
        parts = [
            f"{meta.title or 'This contract'} is a {meta.contract_type.value.replace('_', ' ')} agreement between "
            f"{customer} (customer) and {vendor} (vendor)"
            + (f", dated {meta.effective_date.day} {meta.effective_date:%B %Y}." if meta.effective_date else ".")
        ]
        if meta.contract_value is not None:
            parts.append(f"The stated contract value is {meta.contract_value:,.2f} {meta.currency}.")
        start = next((d.due_date for d in deadlines if d.kind == "start" and d.due_date), None)
        if start or meta.completion_date:
            parts.append(
                "Work " + (f"starts {start.day} {start:%B %Y}" if start else "start date not stated")
                + (f" and must be completed by {meta.completion_date.day} {meta.completion_date:%B %Y}." if meta.completion_date else ".")
            )
        high = sum(1 for r in risks if r.severity is Severity.HIGH)
        parts.append(f"{len(risks)} potential issues were flagged ({high} high severity) for human review.")
        return " ".join(parts)

    def _enrich(self, doc, analyzed, risks, summary, source_id, quality):  # type: ignore[no-untyped-def]
        llm = self.llm
        clause_block = "\n\n".join(f"[{c.key}] {c.text}" for c in analyzed)[:60_000]
        already = "\n".join(f"- {r.title}" for r in risks)
        user = f"already_found:\n{already}\n\n" + wrap_untrusted(source_id, clause_block, "contract")
        try:
            result = llm.complete_json(system=_ENRICH_SYSTEM, user=user, schema=_LLMEnrichment, purpose="contract_enrichment")
        except Exception as exc:  # LLM is an enhancement; deterministic output stands on its own
            logger.warning("LLM enrichment failed; returning deterministic analysis", extra={"error": str(exc)[:200]})
            quality.warnings.append("LLM enrichment failed; deterministic analysis only")
            return summary, risks

        accepted = rejected = 0
        for item in result.additional_risks:
            evidence = []
            for quote in item.quotes:
                ev = verify_quote(doc, quote, source_id=source_id, source_type="contract")
                if ev is None:
                    evidence = []
                    break
                clause = next((c for c in analyzed if c.raw.char_start <= ev.char_start <= c.raw.char_end), None)
                if clause:
                    ev.clause_id, ev.clause_number = clause.key, clause.number
                evidence.append(ev)
            if not evidence or item.category is RiskCategory.UNTRUSTED_INSTRUCTION:
                rejected += 1
                continue
            accepted += 1
            risks.append(RiskFinding(
                risk_id=f"risk-{len(risks) + 1:03d}", category=item.category, severity=item.severity, title=item.title,
                description=item.description, recommendation=item.recommendation, evidence=evidence,
                clause_ids=sorted({e.clause_id for e in evidence if e.clause_id}), confidence=0.7, detected_by=DetectedBy.LLM,
            ))
        # Accept the LLM summary only if every number in it appears in the source.
        numbers = re.findall(r"\d[\d,]*(?:\.\d+)?", result.summary)
        if result.summary.strip() and all(n.replace(",", "") in doc.text.replace(",", "") for n in numbers):
            summary = result.summary.strip()
        else:
            quality.warnings.append("LLM summary rejected: it contained figures not present in the contract")
        quality.analysis_mode = "deterministic+llm"
        quality.llm_model = getattr(llm, "model", None)
        quality.llm_findings_accepted, quality.llm_findings_rejected = accepted, rejected
        return summary, risks
