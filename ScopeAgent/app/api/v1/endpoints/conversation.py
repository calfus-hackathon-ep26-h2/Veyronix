"""Conversation intelligence endpoints.

Scaffold only: request validation and response shapes are final, the AI
processing behind them is not implemented.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, status

from app.core.logging import get_logger
from app.schemas.common import STANDARD_ERROR_RESPONSES
from app.schemas.conversation import (
    ConversationAnalyzeRequest,
    ConversationAnalyzeResponse,
)
from app.services.conversation_service import (
    ConversationService,
    get_conversation_service,
)

router = APIRouter()
logger = get_logger(__name__)


@router.post(
    "/analyze",
    response_model=ConversationAnalyzeResponse,
    status_code=status.HTTP_200_OK,
    summary="Analyse a client conversation for scope signals",
    description=(
        "Accepts a meeting transcript, call transcript, email thread or chat "
        "log and returns structured scope intelligence: a summary, action "
        "items, extracted requirements and scope-creep risks.\n\n"
        "Supply **either** `transcript` (plain text) **or** `turns` "
        "(speaker-attributed). Sending neither is a `422`. `turns` is "
        "preferred when speaker attribution is available.\n\n"
        "> **Scaffold:** responses are placeholders. `meta.placeholder` is "
        "`true` and `meta.status` is `placeholder` until the AI "
        "implementation lands. The request/response contract is stable - "
        "integrate against it now."
    ),
    response_description="Structured conversation analysis (placeholder data).",
    responses=STANDARD_ERROR_RESPONSES,
    tags=["Conversation Intelligence"],
)
async def analyze_conversation(
    payload: ConversationAnalyzeRequest,
    service: ConversationService = Depends(get_conversation_service),
) -> ConversationAnalyzeResponse:
    """Extract requirements, action items and scope risks from a conversation."""
    logger.info("POST /conversation/analyze")
    return await service.analyze(payload)
