"""Deterministic extraction of money, percentages, dates and durations."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

from app.analysis.patterns import find_dates, find_durations, find_money, find_percents, format_like


def test_money_symbols_codes_and_thousands() -> None:
    found = find_money("Fee of $48,000.00, then USD 1,250 and 9.500 EUR? no: EUR 300.")
    amounts = [(m.amount, m.currency) for m in found]
    assert (Decimal("48000.00"), "USD") in amounts
    assert (Decimal("1250"), "USD") in amounts
    assert (Decimal("300"), "EUR") in amounts


def test_money_offsets_point_at_source() -> None:
    text = "Pay $18,000 on completion."
    m = find_money(text, offset=100)[0]
    assert text[m.start - 100 : m.end - 100] == "$18,000"


def test_percent() -> None:
    assert [p.value for p in find_percents("increase by 15% and 2.5 percent")] == [Decimal("15"), Decimal("2.5")]


def test_textual_dates() -> None:
    values = {d.value for d in find_dates("Start 6 January 2027, finish April 30, 2027.")}
    assert values == {date(2027, 1, 6), date(2027, 4, 30)}


def test_ambiguous_numeric_date_is_flagged() -> None:
    d = find_dates("Due 03/04/2027.")[0]
    assert d.ambiguous is True


def test_unambiguous_numeric_date() -> None:
    d = find_dates("Due 2027-05-14.")[0]
    assert d.value == date(2027, 5, 14) and not d.ambiguous


def test_durations_in_days() -> None:
    durations = {(d.count, d.unit): d.days for d in find_durations("two weeks, 30 days and 1 month")}
    assert durations[(2, "week")] == 14
    assert durations[(30, "day")] == 30


def test_format_like_preserves_style() -> None:
    assert format_like("$18,000", Decimal("20700"), "USD") == "$20,700"
