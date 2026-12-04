"""Conversation intelligence contracts.

Turns raw client conversations (meeting transcripts, call recordings, email
threads) into structured scope signals: requirements, commitments made, and
scope-creep risks.
"""

from __future__ import annotations

from enum import Enum

from pydantic import Field, field_validator, model_validator

from app.schemas.common import CamelFriendlyModel, ResponseMeta


class ConversationChannel(str, Enum):
    """Where the conversation took place."""

    MEETING = "meeting"
    CALL = "call"
    EMAIL = "email"
    CHAT = "chat"
    OTHER = "other"


class SentimentLabel(str, Enum):
    POSITIVE = "positive"
    NEUTRAL = "neutral"
    NEGATIVE = "negative"


class RiskLevel(str, Enum):
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"


class ConversationTurn(CamelFriendlyModel):
    """A single utterance within a conversation."""

    speaker: str = Field(
        min_length=1, max_length=120, description="Speaker name or role."
    )
    text: str = Field(min_length=1, max_length=20_000, description="What was said.")
    timestamp_seconds: float | None = Field(
        default=None, ge=0, description="Offset from the start of the recording."
    )


class ConversationAnalyzeRequest(CamelFriendlyModel):
    """Request body for ``POST /api/v1/conversation/analyze``."""

    conversation_id: str | None = Field(
        default=None,
        max_length=128,
        description="Caller's own id for this conversation, echoed back for correlation.",
    )
    project_id: str | None = Field(
        default=None, max_length=128, description="Project the conversation belongs to."
    )
    channel: ConversationChannel = Field(
        default=ConversationChannel.MEETING, description="Conversation medium."
    )
    language: str = Field(
        default="en", min_length=2, max_length=10, description="BCP-47 language tag."
    )
    transcript: str | None = Field(
        default=None,
        max_length=200_000,
        description="Full plain-text transcript. Provide this or `turns`.",
    )
    turns: list[ConversationTurn] | None = Field(
        default=None,
        max_length=5_000,
        description="Speaker-attributed turns. Preferred over `transcript` when available.",
    )

    @field_validator("transcript")
    @classmethod
    def _strip_transcript(cls, value: str | None) -> str | None:
        if value is None:
            return None
        stripped = value.strip()
        return stripped or None

    @field_validator("turns")
    @classmethod
    def _reject_empty_turns(
        cls, value: list[ConversationTurn] | None
    ) -> list[ConversationTurn] | None:
        if value is not None and len(value) == 0:
            raise ValueError("`turns` must contain at least one turn when provided.")
        return value

    @model_validator(mode="after")
    def _require_some_content(self) -> "ConversationAnalyzeRequest":
        """Exactly one source of conversation text is mandatory."""
        if not self.transcript and not self.turns:
            raise ValueError(
                "Provide either `transcript` or `turns`; both were empty."
            )
        return self


class ExtractedRequirement(CamelFriendlyModel):
    """A requirement or commitment detected in the conversation."""

    summary: str = Field(description="One-line statement of the requirement.")
    raised_by: str | None = Field(default=None, description="Who raised it.")
    is_new_scope: bool = Field(
        default=False,
        description="True if it appears to fall outside the agreed scope.",
    )
    confidence: float = Field(
        ge=0.0, le=1.0, description="Model confidence in this extraction."
    )


class ScopeRisk(CamelFriendlyModel):
    """A potential scope-creep signal."""

    description: str = Field(description="What the risk is.")
    level: RiskLevel = Field(description="Assessed severity.")
    evidence: str | None = Field(
        default=None, description="Quote or excerpt supporting the assessment."
    )


class ConversationAnalysis(CamelFriendlyModel):
    """Structured result of analysing one conversation."""

    conversation_id: str | None = Field(default=None, description="Echoed caller id.")
    summary: str = Field(description="Concise summary of the conversation.")
    action_items: list[str] = Field(
        default_factory=list, description="Follow-up actions agreed or implied."
    )
    requirements: list[ExtractedRequirement] = Field(
        default_factory=list, description="Requirements and commitments detected."
    )
    scope_risks: list[ScopeRisk] = Field(
        default_factory=list, description="Scope-creep signals worth reviewing."
    )
    sentiment: SentimentLabel = Field(
        default=SentimentLabel.NEUTRAL, description="Overall client sentiment."
    )
    turn_count: int = Field(ge=0, description="Number of turns considered.")


class ConversationAnalyzeResponse(CamelFriendlyModel):
    """Response body for ``POST /api/v1/conversation/analyze``."""

    meta: ResponseMeta
    data: ConversationAnalysis
