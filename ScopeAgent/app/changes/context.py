"""Everything the change engine needs about the contract, loaded up front.

The service layer builds a ContractContext from the database (after the
permission checks); the engine itself does no I/O, so it is unit-testable with
a context built from an in-memory analysis.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from decimal import Decimal

from app.domain.common import Evidence
from app.domain.contract import Clause, ContractAnalysisResult


@dataclass
class QuotationLine:
    description: str
    amount: Decimal | None
    currency: str | None
    document_label: str
    evidence: Evidence


@dataclass
class ContractContext:
    contract_id: str
    version_number: int
    source_id: str
    analysis: ContractAnalysisResult
    #: clause_id -> proposal_id for changes already awaiting approval
    pending_clause_ids: dict[str, str] = field(default_factory=dict)
    quotation_lines: list[QuotationLine] = field(default_factory=list)
    #: request_id -> clause_id -> normalised hybrid-retrieval score (0..1)
    retrieval_scores: dict[str, dict[str, float]] = field(default_factory=dict)
    significant_change_ratio: float = 0.10

    @property
    def clauses(self) -> list[Clause]:
        return self.analysis.clauses

    def clause(self, clause_id: str) -> Clause | None:
        return next((c for c in self.analysis.clauses if c.clause_id == clause_id), None)

    def clause_evidence(self, clause: Clause, start: int = 0, end: int | None = None) -> Evidence:
        """Evidence for a slice of a clause (offsets relative to the clause)."""
        end = len(clause.text) if end is None else end
        return Evidence(
            source_id=self.source_id, source_type="contract", quote=clause.text[start:end],
            char_start=clause.char_start + start, char_end=clause.char_start + end, page_number=clause.page_start,
            clause_id=clause.clause_id, clause_number=clause.number, validated=True,
        )
