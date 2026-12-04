"""Schemas for the health / readiness endpoints."""

from __future__ import annotations

from datetime import datetime, timezone

from pydantic import Field

from app.schemas.common import CamelFriendlyModel, ServiceState


class DependencyStatus(CamelFriendlyModel):
    """Reported state of one optional integration."""

    name: str = Field(description="Dependency identifier.", examples=["llm"])
    state: ServiceState = Field(description="Current state of the dependency.")
    configured: bool = Field(
        description="Whether credentials/config for this dependency are present."
    )
    detail: str | None = Field(
        default=None, description="Short explanation of the state."
    )


class HealthResponse(CamelFriendlyModel):
    """Payload of ``GET /api/v1/health``."""

    status: ServiceState = Field(
        description="Overall service state. 'ok' means the API is serving traffic."
    )
    service: str = Field(description="Service name.", examples=["HoldMyScope AI Service"])
    version: str = Field(description="Running application version.", examples=["0.1.0"])
    environment: str = Field(description="Deployment environment.", examples=["local"])
    uptime_seconds: float = Field(
        ge=0, description="Seconds elapsed since application startup."
    )
    timestamp: datetime = Field(
        default_factory=lambda: datetime.now(tz=timezone.utc),
        description="UTC time the health check was served.",
    )
    dependencies: list[DependencyStatus] = Field(
        default_factory=list,
        description=(
            "Optional integrations and whether they are configured. None are "
            "required for the service to report 'ok' - the scaffold runs "
            "without any API key or database."
        ),
    )
    docs_url: str = Field(description="Path to the Swagger UI.", examples=["/docs"])
    openapi_url: str = Field(
        description="Path to the OpenAPI JSON document.", examples=["/openapi.json"]
    )
