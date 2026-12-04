"""Shared plumbing for service classes."""

from __future__ import annotations

from app.core.config import Settings, get_settings
from app.core.logging import get_logger, request_id_ctx
from app.schemas.common import ProcessingStatus, ResponseMeta

PLACEHOLDER_NOTE = (
    "Scaffold response. This endpoint's contract is final; the AI "
    "implementation is not wired up yet."
)


class BaseService:
    """Common base for every domain service.

    Holds the settings handle and builds the response envelope so the
    placeholder marking is consistent across all endpoints - and so flipping a
    service to a real implementation is a one-line change at the call site.
    """

    #: Overridden by subclasses; used in log lines.
    service_name: str = "base"

    def __init__(self, settings: Settings | None = None) -> None:
        self.settings = settings or get_settings()
        self.logger = get_logger(f"app.services.{self.service_name}")

    @property
    def llm_configured(self) -> bool:
        """Whether an LLM credential is present. No call is made either way."""
        return bool(self.settings.llm_api_key)

    def build_meta(
        self,
        *,
        placeholder: bool = True,
        model: str | None = None,
        notes: str | None = None,
    ) -> ResponseMeta:
        """Construct the response envelope metadata."""
        return ResponseMeta(
            request_id=request_id_ctx.get(),
            status=(
                ProcessingStatus.PLACEHOLDER if placeholder else ProcessingStatus.COMPLETED
            ),
            model=model,
            placeholder=placeholder,
            notes=notes if notes is not None else (PLACEHOLDER_NOTE if placeholder else None),
        )
