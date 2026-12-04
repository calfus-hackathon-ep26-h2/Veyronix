"""Intent classification, clause matching, deterministic comparison and drafting."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.changes.intent import IntentExtractor
from app.domain.changes import ChangeAction, StatementType
from tests.fixtures.corpus import NON_CHANGE_STATEMENTS, RENOVATION_CONTRACT, VOICE_NOTE_GOLD, VOICE_NOTE_SCRIPT
from tests.helpers import normalize_text, propose


@pytest.fixture(scope="module")
def voice_proposal():  # type: ignore[no-untyped-def]
    return propose(RENOVATION_CONTRACT, VOICE_NOTE_SCRIPT, "voice_note")


@pytest.mark.parametrize(("text", "expected"), sorted(NON_CHANGE_STATEMENTS.items()))
def test_non_change_statements(text: str, expected: str) -> None:
    stype, _, _ = IntentExtractor(llm=None).classify(text)
    assert stype.value == expected


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("Please increase the installation price by 15%.", StatementType.PROPOSED_AMENDMENT),
        ("Maybe we could extend the deadline by a week?", StatementType.PROPOSED_AMENDMENT),
        ("What if we added landscaping to the scope?", StatementType.GENERAL_DISCUSSION),
        ("We don't want to increase the budget.", StatementType.GENERAL_DISCUSSION),
        ("The deposit is $5,000 but it should be $6,500.", StatementType.EXISTING_TERM_CORRECTION),
        ("FYI the cabinets will arrive two weeks late.", StatementType.NEW_INFORMATION),
    ],
)
def test_statement_types(text: str, expected: StatementType) -> None:
    assert IntentExtractor(llm=None).classify(text)[0] == expected


def test_coordinated_requests_are_split() -> None:
    doc = normalize_text("Increase the installation price by 15%, and let's remove the painting work.")
    parsed = IntentExtractor(llm=None).extract(doc, "s", "message", use_llm=False)
    actions = [r.action for p in parsed for r in p.requests]
    assert actions == [ChangeAction.INCREASE_AMOUNT, ChangeAction.REMOVE_SCOPE]
    for p in parsed:
        for e in p.statement.evidence:
            assert doc.text[e.char_start : e.char_end] == e.quote


def test_voice_note_requests_match_gold(voice_proposal) -> None:  # type: ignore[no-untyped-def]
    for gold in VOICE_NOTE_GOLD:
        change = next(c for c in voice_proposal.changes
                      if c.change_type.value == gold["action"] and c.original_clause_number == gold["clause"])
        assert change.supporting_evidence, gold
        if "proposed" in gold:
            fi = change.financial_impact
            assert fi.existing_amount == Decimal(gold["existing"])
            assert fi.proposed_amount == Decimal(gold["proposed"])
            assert fi.delta == Decimal(gold["delta"])
        if "proposed_date" in gold:
            assert str(change.timeline_impact.proposed_date) == gold["proposed_date"]
            assert change.timeline_impact.delta_days == gold["duration_days"]


def test_price_increase_drafts_only_the_number(voice_proposal) -> None:  # type: ignore[no-untyped-def]
    change = next(c for c in voice_proposal.changes if c.original_clause_number == "4.2")
    assert "$20,700" in change.proposed_clause_text and "$18,000" not in change.proposed_clause_text
    assert change.original_clause_text.replace("$18,000", "$20,700") == change.proposed_clause_text
    assert any("only the requested values changed" in c for c in change.validation_checks)


def test_contract_value_follows_line_item(voice_proposal) -> None:  # type: ignore[no-untyped-def]
    total = next(c for c in voice_proposal.changes if c.original_clause_number == "4.1")
    assert "$50,700" in total.proposed_clause_text
    assert voice_proposal.total_financial_delta == Decimal("2700.00")


def test_approval_requirements_come_from_contract(voice_proposal) -> None:  # type: ignore[no-untyped-def]
    roles = {r.party_role for r in voice_proposal.requires_approval_from}
    assert roles == {"customer", "vendor"}
    for change in voice_proposal.changes:
        for req in change.approval_requirements:
            assert req.evidence, "approval requirement must cite the change-management clause"


def test_proposal_is_never_approved_by_ai(voice_proposal) -> None:  # type: ignore[no-untyped-def]
    assert voice_proposal.status.value == "proposed"


def test_same_clause_edits_are_consolidated(voice_proposal) -> None:  # type: ignore[no-untyped-def]
    scope_changes = [c for c in voice_proposal.changes if c.original_clause_number == "2.1"]
    assert len(scope_changes) >= 2
    merged = scope_changes[0].consolidated_clause_text
    assert merged and "electrical maintenance" in merged.lower() and "[Deleted]" in merged


def test_unknown_target_is_flagged_not_invented() -> None:
    proposal = propose(RENOVATION_CONTRACT, "Please increase the helicopter rental fee by 10%.")
    assert proposal.changes == [] or all(not c.ready_for_approval for c in proposal.changes)
    issues = [i.kind for i in proposal.issues] + [i.kind for c in proposal.changes for i in c.issues]
    assert issues, "an unmatched request must surface an issue"


def test_chit_chat_produces_no_changes() -> None:
    proposal = propose(RENOVATION_CONTRACT, "Thanks for the site visit on Tuesday. See you on Monday.")
    assert proposal.changes == []
    assert len(proposal.non_actionable_statements) == 2


@pytest.mark.parametrize(("message", "existing", "proposed"), [
    ("Please add a $500 surcharge to the demolition price.", "6500.00", "7000.00"),
    ("Reduce the painting works by 10%.", "9500.00", "8550.00"),
    ("Increase flooring cost by $1,000.", "14000.00", "15000.00"),
])
def test_amount_changes_hit_the_named_line_item(message: str, existing: str, proposed: str) -> None:
    change = propose(RENOVATION_CONTRACT, message).changes[0]
    assert change.original_clause_number == "4.2"
    assert (change.financial_impact.existing_amount, change.financial_impact.proposed_amount) == (Decimal(existing), Decimal(proposed))


def test_conditional_discount_is_a_price_change_and_not_ready() -> None:
    proposal = propose(RENOVATION_CONTRACT, "Could we also add a 5% discount on flooring if we pay early?")
    assert proposal.statements[0].confidence < 0.9, "question-form requests are tentative"
    primary = next(c for c in proposal.changes if c.original_clause_number == "4.2")
    assert primary.change_type is ChangeAction.DECREASE_AMOUNT
    assert primary.financial_impact.proposed_amount == Decimal("13300.00")
    assert "if we pay early" in (primary.reason or "")
    assert not primary.ready_for_approval
    knock_on = next(c for c in proposal.changes if c.original_clause_number == "4.1")
    assert not knock_on.ready_for_approval, "a consequential edit is only as ready as its cause"
