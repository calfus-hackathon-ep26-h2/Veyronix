"""Schemas shared across every API module."""

from __future__ import annotations

from datetime import datetime, timezone
from enum import Enum
from typing import Any

from pydantic import BaseModel, ConfigDict, Field


class CamelFriendlyModel(BaseModel):
    """Project-wide base model.

    ``extra="forbid"`` makes typos in a client payload a 422 instead of a
    silently ignored field - cheap insurance while the contract is young.
    """

    model_config = ConfigDict(extra="forbid", populate_by_name=True)


class ProcessingStatus(str, Enum):
    """Lifecycle of an AI processing request."""

    COMPLETED = "completed"
    PENDING = "pending"
    FAILED = "failed"
    PLACEHOLDER = "placeholder"
    """Returned by every scaffolded endpoint until real logic lands."""


class ServiceState(str, Enum):
    """Coarse health of the service or one of its dependencies."""

    OK = "ok"
    DEGRADED = "degraded"
    UNAVAILABLE = "unavailable"
    NOT_CONFIGURED = "not_configured"


class ResponseMeta(CamelFriendlyModel):
    """Envelope metadata attached to every AI response."""

    request_id: str = Field(
        default="-",
        description="Correlation id, echoed in the X-Request-ID response header.",
        examples=["3f1a8c2e-5b7d-4c91-9f0a-2d6e8b4c1a73"],
    )
    status: ProcessingStatus = Field(
        default=ProcessingStatus.PLACEHOLDER,
        description="Whether the payload is real output or a scaffold placeholder.",
    )
    generated_at: datetime = Field(
        default_factory=lambda: datetime.now(tz=timezone.utc),
        description="UTC timestamp at which the response was produced.",
    )
    model: str | None = Field(
        default=None,
        description="Identifier of the model that produced the result; null while scaffolded.",
    )
    placeholder: bool = Field(
        default=True,
        description="True while this endpoint returns scaffold data, not AI output.",
    )
    notes: str | None = Field(
        default=None,
        description="Human-readable note about the response, e.g. why it is a placeholder.",
    )


class ErrorDetail(CamelFriendlyModel):
    """Body of the standard error envelope."""

    code: str = Field(description="Stable machine-readable error code.", examples=["VALIDATION_ERROR"])
    message: str = Field(description="Human-readable explanation.")
    details: Any | None = Field(default=None, description="Optional structured context.")
    request_id: str = Field(default="-", description="Correlation id for support.")


class ErrorResponse(CamelFriendlyModel):
    """Every non-2xx response from this service has this shape."""

    error: ErrorDetail


#: Reusable OpenAPI ``responses`` block for endpoints that validate input.
STANDARD_ERROR_RESPONSES: dict[int | str, dict[str, Any]] = {
    422: {"model": ErrorResponse, "description": "Request failed validation."},
    500: {"model": ErrorResponse, "description": "Unexpected internal error."},
}
