"""Quotation intelligence contracts.

Turns a set of scope items into a defensible estimate: effort, cost and the
assumptions behind both.
"""

from __future__ import annotations

from decimal import Decimal
from enum import Enum

from pydantic import Field, field_validator

from app.schemas.common import CamelFriendlyModel, ResponseMeta


class Currency(str, Enum):
    USD = "USD"
    EUR = "EUR"
    GBP = "GBP"
    INR = "INR"


class ComplexityLevel(str, Enum):
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"


class PricingModel(str, Enum):
    FIXED_PRICE = "fixed_price"
    TIME_AND_MATERIALS = "time_and_materials"
    RETAINER = "retainer"


class QuotationLineItemRequest(CamelFriendlyModel):
    """One unit of work the caller wants priced."""

    description: str = Field(
        min_length=3, max_length=1_000, description="What the work item is."
    )
    quantity: float = Field(
        default=1.0, gt=0, le=10_000, description="Units of this item."
    )
    complexity: ComplexityLevel = Field(
        default=ComplexityLevel.MEDIUM, description="Estimated complexity."
    )
    role: str | None = Field(
        default=None,
        max_length=120,
        description="Delivery role expected to perform it, e.g. 'senior-backend'.",
    )

    @field_validator("description")
    @classmethod
    def _strip_description(cls, value: str) -> str:
        stripped = value.strip()
        if len(stripped) < 3:
            raise ValueError("`description` must be at least 3 non-blank characters.")
        return stripped


class QuotationEstimateRequest(CamelFriendlyModel):
    """Request body for ``POST /api/v1/quotations/estimate``."""

    quotation_id: str | None = Field(
        default=None, max_length=128, description="Caller's own quotation id."
    )
    project_id: str | None = Field(default=None, max_length=128)
    currency: Currency = Field(
        default=Currency.USD, description="Currency for the returned amounts."
    )
    pricing_model: PricingModel = Field(
        default=PricingModel.TIME_AND_MATERIALS, description="Commercial model."
    )
    line_items: list[QuotationLineItemRequest] = Field(
        min_length=1,
        max_length=200,
        description="Work items to price. At least one is required.",
    )
    contingency_percent: float = Field(
        default=10.0,
        ge=0.0,
        le=100.0,
        description="Risk buffer applied on top of the estimated effort.",
    )
    notes: str | None = Field(
        default=None, max_length=5_000, description="Free-text context for the estimator."
    )


class QuotationLineItem(CamelFriendlyModel):
    """A priced work item."""

    description: str = Field(description="The work item.")
    role: str | None = Field(default=None, description="Delivery role.")
    complexity: ComplexityLevel = Field(description="Assessed complexity.")
    estimated_hours: float = Field(ge=0, description="Effort estimate in hours.")
    unit_rate: Decimal = Field(ge=0, description="Rate per hour in the chosen currency.")
    subtotal: Decimal = Field(ge=0, description="estimated_hours x unit_rate.")


class QuotationEstimate(CamelFriendlyModel):
    """Structured estimate for a set of work items."""

    quotation_id: str | None = Field(default=None, description="Echoed caller id.")
    currency: Currency = Field(description="Currency of all amounts below.")
    pricing_model: PricingModel = Field(description="Commercial model applied.")
    line_items: list[QuotationLineItem] = Field(
        default_factory=list, description="Per-item breakdown."
    )
    total_hours: float = Field(ge=0, description="Sum of estimated effort.")
    subtotal: Decimal = Field(ge=0, description="Sum of line-item subtotals.")
    contingency_amount: Decimal = Field(
        ge=0, description="Risk buffer applied to the subtotal."
    )
    total_amount: Decimal = Field(ge=0, description="subtotal + contingency_amount.")
    assumptions: list[str] = Field(
        default_factory=list, description="Assumptions the estimate rests on."
    )
    confidence: float = Field(
        ge=0.0, le=1.0, description="Model confidence in the estimate."
    )


class QuotationEstimateResponse(CamelFriendlyModel):
    """Response body for ``POST /api/v1/quotations/estimate``."""

    meta: ResponseMeta
    data: QuotationEstimate
