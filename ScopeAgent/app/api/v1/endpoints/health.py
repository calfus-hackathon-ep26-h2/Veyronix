"""Health and readiness endpoints.

Deliberately dependency-free: these must answer even when no LLM key, no
speech-to-text key and no database are configured.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, status

from app.schemas.health import HealthResponse
from app.services.health_service import HealthService, get_health_service

router = APIRouter()


@router.get(
    "/health",
    response_model=HealthResponse,
    status_code=status.HTTP_200_OK,
    summary="Service health check",
    description=(
        "Returns the running state of the AI service, its version and "
        "environment, process uptime, and which optional integrations are "
        "configured.\n\n"
        "**Always returns 200 while the process is serving traffic.** Missing "
        "LLM, speech-to-text or database configuration is reported as "
        "`not_configured` in `dependencies` and does **not** degrade the "
        "overall status - the service is designed to run without them.\n\n"
        "Suitable as a liveness and readiness probe for the consuming backend."
    ),
    response_description="Current service status and basic service information.",
    tags=["Health"],
)
async def health_check(
    service: HealthService = Depends(get_health_service),
) -> HealthResponse:
    """Report service status, version and dependency configuration."""
    return service.check()
