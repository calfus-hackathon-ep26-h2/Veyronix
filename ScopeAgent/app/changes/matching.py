"""Clause matching: which clause of the base version does a request touch?

Lexical evidence (IDF-weighted term overlap, exact phrase hits), structural
priors (clause category for the requested action, presence of the right kind
of value) and - when available - hybrid-retrieval scores are combined. Every
component is visible in the result so a match can be explained.
"""

from __future__ import annotations

import math
import re

from app.analysis.patterns import find_dates, find_money
from app.domain.changes import ChangeAction, ChangeRequest, ClauseMatch
from app.domain.contract import Clause, ClauseCategory as C
from app.providers.embeddings import tokenize

_PREFERRED: dict[str, tuple[C, ...]] = {
    "financial": (C.CONTRACT_VALUE, C.PAYMENT_TERMS),
    "timeline": (C.TIMELINE,),
    "scope": (C.SCOPE_OF_WORK, C.DELIVERABLES),
    "other": (),
}
_SKIP = {C.PARTIES, C.DEFINITIONS}
_GENERIC = {"work", "price", "cost", "item", "term", "amount", "clause"}


class ClauseMatcher:
    def __init__(self, clauses: list[Clause]) -> None:
        self.clauses = [c for c in clauses if c.category not in _SKIP and c.clause_id not in ("cl-preamble", "cl-signatures")]
        docs = [set(tokenize(c.text)) for c in self.clauses]
        n = max(1, len(docs))
        vocab = {t for d in docs for t in d}
        self.idf = {t: math.log(1 + n / (1 + sum(1 for d in docs if t in d))) for t in vocab}
        self.tokens = {c.clause_id: d for c, d in zip(self.clauses, docs)}

    def rank(self, req: ChangeRequest, retrieval: dict[str, float] | None = None) -> list[ClauseMatch]:
        target_tokens = [t for t in tokenize(req.target)]
        if not target_tokens:
            return []
        preferred = _PREFERRED[req.action.domain]
        results: list[ClauseMatch] = []
        for clause in self.clauses:
            ctoks = self.tokens[clause.clause_id]
            matched = [t for t in target_tokens if t in ctoks]
            if not matched and not (retrieval and retrieval.get(clause.clause_id, 0) > 0.5):
                continue
            weight = sum(self.idf.get(t, 1.0) * (0.4 if t in _GENERIC else 1.0) for t in matched)
            total = sum(self.idf.get(t, 1.0) * (0.4 if t in _GENERIC else 1.0) for t in target_tokens) or 1.0
            score = 3.0 * weight / total
            lowered = clause.text.lower()
            if req.target.lower() in lowered:
                score += 1.5
            if clause.category in preferred:
                score += 1.5
            elif any(c in preferred for c in clause.secondary_categories):
                score += 0.5
            domain = req.action.domain
            if domain == "financial" and find_money(clause.text):
                score += 0.75
            if domain == "timeline" and find_dates(clause.text):
                score += 0.75
            if req.action is ChangeAction.REMOVE_SCOPE and re.search(r"\([a-z]\)", clause.text):
                score += 0.5
            method = "lexical"
            if retrieval and clause.clause_id in retrieval:
                score += 1.5 * retrieval[clause.clause_id]
                method = "lexical+hybrid"
            results.append(ClauseMatch(
                clause_id=clause.clause_id, clause_number=clause.number, heading=clause.heading, category=clause.category.value,
                score=round(score, 3), matched_terms=matched, method=method,
            ))
        return sorted(results, key=lambda m: m.score, reverse=True)

    def best(self, req: ChangeRequest, retrieval: dict[str, float] | None = None, minimum: float = 2.0) -> ClauseMatch | None:
        ranked = self.rank(req, retrieval)
        return ranked[0] if ranked and ranked[0].score >= minimum else None


def match_confidence(match: ClauseMatch) -> float:
    """Map an unbounded score to 0..1 (score ~6 -> 0.9)."""
    return round(min(0.95, 0.35 + match.score / 11), 3)
