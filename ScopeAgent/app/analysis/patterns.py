"""Deterministic extractors for amounts, percentages, dates and durations.

Calculations and comparisons on these values never go through an LLM.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date
from decimal import Decimal, InvalidOperation

_SYMBOLS = {"$": "USD", "€": "EUR", "£": "GBP", "₹": "INR"}
_CODES = "USD|EUR|GBP|INR|AUD|CAD|SGD|AED|CHF|JPY"

MONEY_RE = re.compile(
    rf"(?:(?P<sym>[$€£₹])\s?|(?P<code>{_CODES})\s?)(?P<num>\d{{1,3}}(?:,\d{{3}})+(?:\.\d{{1,2}})?|\d+(?:\.\d{{1,2}})?)"
    rf"|(?P<num2>\d{{1,3}}(?:,\d{{3}})+(?:\.\d{{1,2}})?|\d+(?:\.\d{{1,2}})?)\s?(?P<code2>{_CODES})\b"
)
PERCENT_RE = re.compile(r"(?P<num>\d+(?:\.\d+)?)\s?(?:%|per\s?cent\b|percent\b)", re.IGNORECASE)

_MONTHS = {
    m: i
    for i, names in enumerate(
        [("jan", "january"), ("feb", "february"), ("mar", "march"), ("apr", "april"), ("may",), ("jun", "june"),
         ("jul", "july"), ("aug", "august"), ("sep", "sept", "september"), ("oct", "october"), ("nov", "november"),
         ("dec", "december")],
        start=1,
    )
    for m in names
}
_MONTH_ALT = "|".join(sorted(_MONTHS, key=len, reverse=True))
DATE_DMY_TEXT = re.compile(rf"\b(?P<d>\d{{1,2}})(?:st|nd|rd|th)?\s+(?:of\s+)?(?P<m>{_MONTH_ALT})\.?,?\s+(?P<y>\d{{4}})\b", re.I)
DATE_MDY_TEXT = re.compile(rf"\b(?P<m>{_MONTH_ALT})\.?\s+(?P<d>\d{{1,2}})(?:st|nd|rd|th)?,?\s+(?P<y>\d{{4}})\b", re.I)
DATE_ISO = re.compile(r"\b(?P<y>\d{4})-(?P<m>\d{2})-(?P<d>\d{2})\b")
DATE_NUMERIC = re.compile(r"\b(?P<a>\d{1,2})[/.](?P<b>\d{1,2})[/.](?P<y>\d{4})\b")

_WORD_NUMBERS = {
    "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
    "ten": 10, "eleven": 11, "twelve": 12, "fourteen": 14, "fifteen": 15, "twenty": 20, "thirty": 30,
    "forty-five": 45, "sixty": 60, "ninety": 90, "a": 1, "an": 1,
}
_UNIT_DAYS = {"day": 1, "week": 7, "month": 30, "year": 365}
DURATION_RE = re.compile(
    rf"\b(?P<n>\d+|{'|'.join(sorted(_WORD_NUMBERS, key=len, reverse=True))})(?:\s*\((?P<paren>\d+)\))?\s*"
    r"(?:working\s+|business\s+|calendar\s+)?(?P<unit>day|week|month|year)s?'?\b",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class Span:
    start: int
    end: int
    raw: str


@dataclass(frozen=True)
class MoneyMatch(Span):
    amount: Decimal
    currency: str


@dataclass(frozen=True)
class PercentMatch(Span):
    value: Decimal


@dataclass(frozen=True)
class DateMatch(Span):
    value: date
    ambiguous: bool = False
    style: str = "dmy_text"


@dataclass(frozen=True)
class DurationMatch(Span):
    days: int
    unit: str
    count: int


def find_money(text: str, offset: int = 0) -> list[MoneyMatch]:
    out = []
    for m in MONEY_RE.finditer(text):
        num = m.group("num") or m.group("num2")
        cur = _SYMBOLS.get(m.group("sym") or "") or m.group("code") or m.group("code2")
        try:
            amount = Decimal(num.replace(",", ""))
        except (InvalidOperation, AttributeError):
            continue
        out.append(MoneyMatch(m.start() + offset, m.end() + offset, m.group(0), amount, (cur or "USD").upper()))
    return out


def find_percents(text: str, offset: int = 0) -> list[PercentMatch]:
    return [
        PercentMatch(m.start() + offset, m.end() + offset, m.group(0), Decimal(m.group("num")))
        for m in PERCENT_RE.finditer(text)
    ]


def _safe_date(y: int, m: int, d: int) -> date | None:
    try:
        return date(y, m, d)
    except ValueError:
        return None


def find_dates(text: str, offset: int = 0) -> list[DateMatch]:
    found: list[DateMatch] = []
    taken: list[tuple[int, int]] = []

    def free(s: int, e: int) -> bool:
        return all(e <= a or s >= b for a, b in taken)

    for regex, style in ((DATE_DMY_TEXT, "dmy_text"), (DATE_MDY_TEXT, "mdy_text"), (DATE_ISO, "iso")):
        for m in regex.finditer(text):
            if not free(m.start(), m.end()):
                continue
            month = int(m.group("m")) if style == "iso" else _MONTHS[m.group("m").lower().rstrip(".")]
            value = _safe_date(int(m.group("y")), month, int(m.group("d")))
            if value:
                taken.append((m.start(), m.end()))
                found.append(DateMatch(m.start() + offset, m.end() + offset, m.group(0), value, False, style))
    for m in DATE_NUMERIC.finditer(text):
        if not free(m.start(), m.end()):
            continue
        a, b, y = int(m.group("a")), int(m.group("b")), int(m.group("y"))
        dmy, mdy = _safe_date(y, b, a), _safe_date(y, a, b)
        value = dmy or mdy
        if value:
            # 03/04/2027 is valid either way: flag it rather than guess silently.
            ambiguous = bool(dmy and mdy and dmy != mdy)
            found.append(DateMatch(m.start() + offset, m.end() + offset, m.group(0), value, ambiguous, "numeric"))
    return sorted(found, key=lambda x: x.start)


def find_durations(text: str, offset: int = 0) -> list[DurationMatch]:
    out = []
    for m in DURATION_RE.finditer(text):
        token = m.group("paren") or m.group("n")
        count = int(token) if token.isdigit() else _WORD_NUMBERS.get(token.lower())
        if count is None:
            continue
        unit = m.group("unit").lower()
        out.append(DurationMatch(m.start() + offset, m.end() + offset, m.group(0), count * _UNIT_DAYS[unit], unit, count))
    return out


def format_like(original_raw: str, amount: Decimal, currency: str) -> str:
    """Render ``amount`` in the same style as ``original_raw`` ($18,000.00 -> $20,700.00)."""
    q = amount.quantize(Decimal("0.01"))
    has_cents = "." in original_raw
    has_commas = "," in original_raw
    body = f"{q:,.2f}" if has_commas else f"{q:.2f}"
    if not has_cents:
        body = body.rsplit(".", 1)[0]
    sym = next((s for s in _SYMBOLS if original_raw.startswith(s)), None)
    if sym:
        return f"{sym}{body}"
    if original_raw[:3].upper() == currency:
        sep = " " if len(original_raw) > 3 and original_raw[3] == " " else ""
        return f"{currency}{sep}{body}"
    return f"{body} {currency}"


def format_date_like(original: DateMatch, value: date) -> str:
    month_name = value.strftime("%B")
    if original.style == "dmy_text":
        return f"{value.day} {month_name} {value.year}"
    if original.style == "mdy_text":
        return f"{month_name} {value.day}, {value.year}"
    if original.style == "iso":
        return value.isoformat()
    return value.strftime("%d/%m/%Y")
