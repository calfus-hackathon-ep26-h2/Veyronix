"""Primitives shared across domains: evidence, money, confidence."""

from __future__ import annotations

from decimal import ROUND_HALF_UP, Decimal
from enum import Enum

from pydantic import BaseModel, ConfigDict, Field


class DomainModel(BaseModel):
    model_config = ConfigDict(extra="forbid", populate_by_name=True, use_enum_values=False)


class DetectedBy(str, Enum):
    RULE = "rule"
    LLM = "llm"
    RULE_AND_LLM = "rule_and_llm"


class Evidence(DomainModel):
    """A pointer back into an original source. Every finding carries one.

    ``quote`` is always an exact substring of the source's normalized text at
    ``[char_start, char_end)``; the evidence validator enforces that.
    """

    source_id: str = Field(description="AI-side id of the source document.")
    source_type: str | None = Field(default=None, description="contract, quotation, voice_note ...")
    external_ref: str | None = Field(default=None, description="Backend's id for the source.")
    quote: str = Field(description="Exact text from the source.")
    char_start: int | None = Field(default=None, ge=0)
    char_end: int | None = Field(default=None, ge=0)
    page_number: int | None = Field(default=None, ge=1)
    clause_id: str | None = None
    clause_number: str | None = None
    start_ms: int | None = Field(default=None, ge=0, description="Audio offset, if any.")
    end_ms: int | None = Field(default=None, ge=0)
    speaker: str | None = None
    validated: bool = Field(default=False, description="Quote verified against the source text.")


class Money(DomainModel):
    amount: Decimal
    currency: str = Field(default="USD", min_length=3, max_length=3)

    def quantized(self) -> Decimal:
        return self.amount.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)

    def format(self) -> str:
        symbols = {"USD": "$", "EUR": "€", "GBP": "£", "INR": "₹"}
        q = self.quantized()
        body = f"{q:,.2f}"
        return f"{symbols[self.currency]}{body}" if self.currency in symbols else f"{self.currency} {body}"


def confidence_label(value: float) -> str:
    if value >= 0.8:
        return "high"
    if value >= 0.5:
        return "medium"
    return "low"
