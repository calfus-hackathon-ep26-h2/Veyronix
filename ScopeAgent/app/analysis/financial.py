"""Quotation / invoice parsing into line items, totals and tax."""

from __future__ import annotations

import re
import uuid
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal

from app.analysis.patterns import find_dates, find_money
from app.domain.documents import NormalizedDocument

_TOTALS = re.compile(r"^\s*(?P<kind>sub-?total|tax|vat|gst|total(?: due| amount)?|grand total|amount due)\b", re.I)
_DOCNUM = re.compile(r"\b(?:quotation|quote|invoice)\s*(?:no\.?|number|#)?\s*(?P<num>[A-Z]{1,4}-?\d[\w-]{2,})", re.I)


@dataclass
class ParsedLine:
    description: str
    amount: Decimal | None
    currency: str | None
    char_start: int
    char_end: int
    page_number: int | None
    quantity: Decimal | None = None
    unit_price: Decimal | None = None
    row_id: uuid.UUID | None = None


@dataclass
class ParsedFinancialDocument:
    doc_type: str
    document_number: str | None
    issued_on: date | None
    currency: str | None
    subtotal: Decimal | None
    tax: Decimal | None
    total: Decimal | None
    lines: list[ParsedLine] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    @property
    def label(self) -> str:
        return f"{self.doc_type.capitalize()} {self.document_number}" if self.document_number else self.doc_type.capitalize()


def parse_financial(doc: NormalizedDocument, doc_type: str) -> ParsedFinancialDocument:
    num = _DOCNUM.search(doc.text)
    dates = find_dates(doc.text)
    out = ParsedFinancialDocument(doc_type=doc_type, document_number=num.group("num") if num else None,
                                  issued_on=dates[0].value if dates else None, currency=None, subtotal=None, tax=None, total=None)
    for seg in doc.segments:
        monies = find_money(seg.text)
        if not monies:
            continue
        last = monies[-1]
        t = _TOTALS.match(seg.text)
        if t:
            kind = t.group("kind").lower()
            if kind.startswith("sub"):
                out.subtotal = last.amount
            elif kind in ("tax", "vat", "gst"):
                out.tax = last.amount
            else:
                out.total = last.amount
            out.currency = out.currency or last.currency
            continue
        desc = seg.text[: last.start].strip()
        desc = re.sub(r"^\d{1,3}[.)]\s*", "", desc).rstrip(" -–:|").strip()
        if len(desc) < 3:
            continue
        out.currency = out.currency or last.currency
        out.lines.append(ParsedLine(description=desc, amount=last.amount, currency=last.currency, char_start=seg.char_start,
                                    char_end=seg.char_end, page_number=seg.page_number))
    if out.lines and out.subtotal is not None:
        computed = sum((l.amount for l in out.lines if l.amount is not None), Decimal("0"))
        if computed != out.subtotal:
            out.warnings.append(f"Line items total {computed:,.2f} but the subtotal is {out.subtotal:,.2f}.")
    if out.subtotal is not None and out.tax is not None and out.total is not None and out.subtotal + out.tax != out.total:
        out.warnings.append(f"Subtotal + tax ({out.subtotal + out.tax:,.2f}) does not equal the total ({out.total:,.2f}).")
    return out
