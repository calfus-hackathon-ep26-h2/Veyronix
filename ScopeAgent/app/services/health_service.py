"""Health reporting service.

The only service in this package with a *real* implementation - health must
report the truth from day one.
"""

from __future__ import annotations

import time

from app.core.config import Settings, get_settings
from app.schemas.common import ServiceState
from app.schemas.health import DependencyStatus, HealthResponse

#: Monotonic timestamp captured at import, used to derive uptime.
_PROCESS_START = time.monotonic()

def _detail(name: str, configured: bool, s: Settings) -> str:
    """What each dependency means for behaviour (never its secret values)."""
    if name == "database":
        return ("Configured; connectivity, pgvector and migrations are checked by /ready." if configured
                else "Not configured: contract, input, change and job endpoints return 503.")
    if name == "llm":
        return (f"{s.llm_provider} enrichment enabled; every output is schema- and evidence-validated." if configured
                else "Not configured: analysis and change extraction run in deterministic mode.")
    if name == "speech_to_text":
        return (f"{s.stt_provider} transcription enabled." if configured
                else "Not configured: audio inputs are rejected; transcripts and text are accepted.")
    if name == "embeddings":
        return (f"{s.embedding_provider} embeddings"
                + (" (deterministic lexical hashing; no model or network)." if s.embedding_provider == "hashing" else "."))
    return "Configured." if configured else "Not configured."


class HealthService:
    """Builds the health payload."""

    def __init__(self, settings: Settings | None = None) -> None:
        self.settings = settings or get_settings()

    def uptime_seconds(self) -> float:
        return round(time.monotonic() - _PROCESS_START, 3)

    def dependencies(self) -> list[DependencyStatus]:
        """Describe optional integrations.

        None of these are required: an unconfigured dependency is reported as
        ``not_configured``, never as a failure, because the scaffold is meant
        to run with no keys at all (deterministic mode).
        """
        statuses: list[DependencyStatus] = []
        for name, configured in self.settings.configured_integrations().items():
            statuses.append(
                DependencyStatus(
                    name=name,
                    state=ServiceState.OK if configured else ServiceState.NOT_CONFIGURED,
                    configured=configured,
                    detail=_detail(name, configured, self.settings),
                )
            )
        return statuses

    def check(self) -> HealthResponse:
        """Return the current health of the service."""
        return HealthResponse(
            status=ServiceState.OK,
            service=self.settings.app_name,
            version=self.settings.app_version,
            environment=self.settings.app_env,
            uptime_seconds=self.uptime_seconds(),
            dependencies=self.dependencies(),
            docs_url="/docs",
            openapi_url="/openapi.json",
        )


def get_health_service() -> HealthService:
    """FastAPI dependency provider."""
    return HealthService()
