"""Change pipeline: normalized input + contract context -> proposal set.

    statements -> requests -> clause match -> comparison -> amendment -> validation

A plain sequential pipeline. It has no loops, branches back or human-in-the-
loop pauses inside the AI service (approval happens in the backend), so a graph
framework would add a dependency without adding capability.
"""

from __future__ import annotations

import re

from app.analysis.patterns import find_dates, find_money, find_percents
from app.changes.amendment import AmendmentGenerator
from app.changes.comparison import ComparisonEngine, ComparisonOutcome
from app.changes.context import ContractContext
from app.changes.intent import IntentExtractor, ParsedStatement
from app.domain.changes import ChangeProposalSet, ChangeRequest, StatementType
from app.domain.documents import NormalizedDocument
from app.providers.registry import get_llm


class ChangePipeline:
    def __init__(self, intent: IntentExtractor | None = None) -> None:
        self.intent = intent or IntentExtractor()

    def extract(self, doc: NormalizedDocument, source_id: str, source_type: str) -> list[ParsedStatement]:
        return self.intent.extract(doc, source_id, source_type)

    def compare(self, ctx: ContractContext, requests: list[ChangeRequest]) -> list[ComparisonOutcome]:
        engine = ComparisonEngine(ctx)
        return [engine.compare(r) for r in requests]

    def propose(self, doc: NormalizedDocument, ctx: ContractContext, source_id: str, source_type: str,
                proposal_id: str | None = None) -> ChangeProposalSet:
        parsed = self.extract(doc, source_id, source_type)
        detect_contradictions(parsed, ctx)
        requests = [r for p in parsed for r in p.requests]
        outcomes = self.compare(ctx, requests)
        mode = "deterministic+llm" if get_llm().available else "deterministic"
        return AmendmentGenerator(ctx).build(outcomes, [p.statement for p in parsed], source_id, mode, proposal_id)


def detect_contradictions(parsed: list[ParsedStatement], ctx: ContractContext) -> None:
    """Statements asserting an agreed value that the contract does not contain."""
    contract_text = "\n".join(c.text for c in ctx.clauses)
    for p in parsed:
        st = p.statement
        if st.statement_type is not StatementType.GENERAL_DISCUSSION or not re.search(
            r"as agreed|we agreed|the contract says|according to the contract|the agreed", st.text, re.I):
            continue
        values = [m.raw for m in find_money(st.text)] + [m.raw for m in find_percents(st.text)] + [m.raw for m in find_dates(st.text)]
        missing = [v for v in values if v.replace(" ", "") not in contract_text.replace(" ", "")]
        if values and missing:
            st.statement_type = StatementType.CONTRADICTION
            st.rationale = f"Asserts {', '.join(missing)} as agreed, but version {ctx.version_number} of the contract does not contain it."
            st.confidence = 0.75
