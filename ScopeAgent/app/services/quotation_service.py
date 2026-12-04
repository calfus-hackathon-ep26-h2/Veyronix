"""Quotation intelligence service (placeholder implementation)."""

from __future__ import annotations

from decimal import Decimal

from app.schemas.quotation import (
    QuotationEstimate,
    QuotationEstimateRequest,
    QuotationEstimateResponse,
    QuotationLineItem,
)
from app.services.base import BaseService

#: Deterministic stub rate so the placeholder arithmetic is self-consistent.
#: Real rate cards will come from configuration or the backend, never a constant.
_PLACEHOLDER_HOURLY_RATE = Decimal("0.00")
_PLACEHOLDER_HOURS_BY_COMPLEXITY = {"low": 4.0, "medium": 8.0, "high": 16.0}


class QuotationService(BaseService):
    """Produces effort and cost estimates for a set of scope items."""

    service_name = "quotation"

    async def estimate(
        self, payload: QuotationEstimateRequest
    ) -> QuotationEstimateResponse:
        """Estimate effort and cost for the supplied line items.

        The arithmetic below is real (so the response is internally consistent
        and the shape is easy to assert against) but every input to it is a
        placeholder: hours come from a fixed table and the rate is zero.

        TODO(ai): replace the lookup table with model-driven effort estimation
        informed by historical project data, and source rates from a real rate
        card rather than a module constant.
        """
        self.logger.info(
            "Quotation estimate requested (placeholder)",
            extra={
                "line_item_count": len(payload.line_items),
                "currency": payload.currency.value,
                "pricing_model": payload.pricing_model.value,
            },
        )

        line_items: list[QuotationLineItem] = []
        total_hours = 0.0
        subtotal = Decimal("0.00")

        for item in payload.line_items:
            hours = _PLACEHOLDER_HOURS_BY_COMPLEXITY[item.complexity.value] * item.quantity
            line_subtotal = (Decimal(str(hours)) * _PLACEHOLDER_HOURLY_RATE).quantize(
                Decimal("0.01")
            )
            line_items.append(
                QuotationLineItem(
                    description=item.description,
                    role=item.role,
                    complexity=item.complexity,
                    estimated_hours=hours,
                    unit_rate=_PLACEHOLDER_HOURLY_RATE,
                    subtotal=line_subtotal,
                )
            )
            total_hours += hours
            subtotal += line_subtotal

        contingency = (
            subtotal * Decimal(str(payload.contingency_percent)) / Decimal("100")
        ).quantize(Decimal("0.01"))

        estimate = QuotationEstimate(
            quotation_id=payload.quotation_id,
            currency=payload.currency,
            pricing_model=payload.pricing_model,
            line_items=line_items,
            total_hours=round(total_hours, 2),
            subtotal=subtotal,
            contingency_amount=contingency,
            total_amount=subtotal + contingency,
            assumptions=[
                "Placeholder estimate - effort derived from a fixed lookup table.",
                "Placeholder rate card - all monetary amounts are zero.",
            ],
            confidence=0.0,
        )
        return QuotationEstimateResponse(meta=self.build_meta(), data=estimate)


def get_quotation_service() -> QuotationService:
    """FastAPI dependency provider."""
    return QuotationService()
