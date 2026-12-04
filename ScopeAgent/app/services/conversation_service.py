"""Conversation intelligence service (placeholder implementation).

Replace the bodies of the public methods with real LLM orchestration. The
signatures and return types are the contract the API layer depends on and
should not need to change.
"""

from __future__ import annotations

from app.schemas.conversation import (
    ConversationAnalysis,
    ConversationAnalyzeRequest,
    ConversationAnalyzeResponse,
    ExtractedRequirement,
    RiskLevel,
    ScopeRisk,
    SentimentLabel,
)
from app.services.base import BaseService


class ConversationService(BaseService):
    """Extracts scope signals from client conversations."""

    service_name = "conversation"

    async def analyze(
        self, payload: ConversationAnalyzeRequest
    ) -> ConversationAnalyzeResponse:
        """Analyse a conversation and return structured scope signals.

        TODO(ai): transcribe audio when given, chunk the transcript, run the
        extraction prompt against the configured LLM, and validate the model
        output back into :class:`ConversationAnalysis`.
        """
        turn_count = len(payload.turns) if payload.turns else 0
        self.logger.info(
            "Conversation analysis requested (placeholder)",
            extra={
                "channel": payload.channel.value,
                "turn_count": turn_count,
                "has_transcript": payload.transcript is not None,
                "llm_configured": self.llm_configured,
            },
        )

        analysis = ConversationAnalysis(
            conversation_id=payload.conversation_id,
            summary=(
                "Placeholder summary. Conversation accepted and validated; no "
                "AI analysis has been performed."
            ),
            action_items=["Placeholder action item - no extraction performed."],
            requirements=[
                ExtractedRequirement(
                    summary="Placeholder requirement - no extraction performed.",
                    raised_by=payload.turns[0].speaker if payload.turns else None,
                    is_new_scope=False,
                    confidence=0.0,
                )
            ],
            scope_risks=[
                ScopeRisk(
                    description="Placeholder risk - no scope analysis performed.",
                    level=RiskLevel.LOW,
                    evidence=None,
                )
            ],
            sentiment=SentimentLabel.NEUTRAL,
            turn_count=turn_count,
        )
        return ConversationAnalyzeResponse(meta=self.build_meta(), data=analysis)


def get_conversation_service() -> ConversationService:
    """FastAPI dependency provider - override in tests with ``app.dependency_overrides``."""
    return ConversationService()
