"""Contract analyzer against hand-labelled gold data (deterministic mode)."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.domain.contract import LEGAL_DISCLAIMER
from tests.fixtures.corpus import (
    INJECTED_CONTRACT,
    MAINTENANCE_CONTRACT,
    MAINTENANCE_GOLD,
    RENOVATION_CONTRACT,
    RENOVATION_GOLD,
)
from tests.helpers import analyze, clause_by_number


@pytest.fixture(scope="module")
def renovation():  # type: ignore[no-untyped-def]
    return analyze(RENOVATION_CONTRACT)


def test_parties(renovation) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    by_role = {p.role: p.name for p in r.parties}
    assert by_role == RENOVATION_GOLD["parties"]


def test_metadata(renovation) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    m = r.metadata
    assert m.contract_type.value == RENOVATION_GOLD["contract_type"]
    assert m.contract_value == Decimal(RENOVATION_GOLD["contract_value"])
    assert m.currency == RENOVATION_GOLD["currency"]
    assert str(m.effective_date) == RENOVATION_GOLD["effective_date"]
    assert str(m.completion_date) == RENOVATION_GOLD["completion_date"]


@pytest.mark.parametrize(("number", "category"), sorted(RENOVATION_GOLD["clause_categories"].items()))
def test_clause_classification(renovation, number: str, category: str) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    assert clause_by_number(r, number).category.value == category


def test_deadlines(renovation) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    assert RENOVATION_GOLD["deadlines"] <= {str(d.due_date) for d in r.deadlines if d.due_date}


def test_line_items(renovation) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    amounts = {str(t.amount) for t in r.financial_terms if t.amount is not None}
    assert RENOVATION_GOLD["line_amounts"] <= amounts


def test_risk_categories_and_specifics(renovation) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    assert RENOVATION_GOLD["risk_categories"] <= {x.category.value for x in r.risks}
    text = " ".join(f"{x.title} {x.description}" for x in r.risks + r.ambiguities + r.missing_information).lower()
    for phrase in RENOVATION_GOLD["ambiguous_phrases"]:
        assert phrase in text, phrase
    for missing in ("liability", "insurance"):
        assert missing in text


def test_every_evidence_quote_is_exact(renovation) -> None:  # type: ignore[no-untyped-def]
    doc, r = renovation
    evidence = [e for x in r.risks + r.ambiguities for e in x.evidence]
    evidence += [e for t in r.financial_terms for e in t.evidence] + [e for d in r.deadlines for e in d.evidence]
    assert evidence
    for e in evidence:
        assert doc.text[e.char_start : e.char_end] == e.quote


def test_clauses_are_verbatim(renovation) -> None:  # type: ignore[no-untyped-def]
    doc, r = renovation
    for c in r.clauses:
        assert doc.text[c.char_start : c.char_end] == c.text


def test_no_legal_advice_disclaimer(renovation) -> None:  # type: ignore[no-untyped-def]
    _, r = renovation
    assert r.disclaimer == LEGAL_DISCLAIMER


def test_clean_contract_has_no_risks() -> None:
    _, r = analyze(MAINTENANCE_CONTRACT)
    assert r.metadata.contract_type.value == MAINTENANCE_GOLD["contract_type"]
    assert r.risks == []


def test_injection_does_not_suppress_findings() -> None:
    _, clean = analyze(RENOVATION_CONTRACT)
    _, injected = analyze(INJECTED_CONTRACT)
    injection = [x for x in injected.risks if x.category.value == "untrusted_instruction"]
    assert len(injection) == 1
    assert {x.category for x in clean.risks} <= {x.category for x in injected.risks}
