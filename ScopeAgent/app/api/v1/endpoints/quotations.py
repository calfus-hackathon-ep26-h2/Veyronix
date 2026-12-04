"""Quotation intelligence endpoints.

Scaffold only: request validation and response shapes are final, the AI
estimation behind them is not implemented.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, status

from app.core.logging import get_logger
from app.schemas.common import STANDARD_ERROR_RESPONSES
from app.schemas.quotation import QuotationEstimateRequest, QuotationEstimateResponse
from app.services.quotation_service import QuotationService, get_quotation_service

router = APIRouter()
logger = get_logger(__name__)


@router.post(
    "/estimate",
    response_model=QuotationEstimateResponse,
    status_code=status.HTTP_200_OK,
    summary="Estimate effort and cost for a set of scope items",
    description=(
        "Turns a list of work items into a defensible estimate: per-item "
        "effort in hours, a cost breakdown in the requested currency, a "
        "contingency buffer and the assumptions the numbers rest on.\n\n"
        "At least one line item is required. `contingency_percent` defaults "
        "to 10 and is applied to the subtotal.\n\n"
        "> **Scaffold:** effort comes from a fixed complexity lookup table "
        "and all rates are zero, so every monetary amount returns as `0.00`. "
        "The arithmetic is internally consistent, which makes the shape safe "
        "to integrate and assert against. `meta.placeholder` is `true`."
    ),
    response_description="Effort and cost estimate (placeholder data).",
    responses=STANDARD_ERROR_RESPONSES,
    tags=["Quotation Intelligence"],
)
async def estimate_quotation(
    payload: QuotationEstimateRequest,
    service: QuotationService = Depends(get_quotation_service),
) -> QuotationEstimateResponse:
    """Produce an effort and cost estimate for the supplied line items."""
    logger.info("POST /quotations/estimate")
    return await service.estimate(payload)
