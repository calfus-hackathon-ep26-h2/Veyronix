"""Request-context dependency: service auth + trusted context headers."""

from __future__ import annotations

from typing import Annotated

from fastapi import Depends, Header
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.config import get_settings
from app.core.exceptions import AuthenticationError
from app.core.logging import request_id_ctx
from app.core.security import (
    PartyRole,
    RequestContext,
    parse_permissions,
    validate_identifier,
    verify_service_token,
)

_bearer = HTTPBearer(auto_error=False, description="Service token shared between the backend and this service (AI_SERVICE_TOKEN).")


def get_context(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
    x_tenant_id: Annotated[str | None, Header(description="Tenant of the acting user (trusted, from the backend).")] = None,
    x_workspace_id: Annotated[str | None, Header(description="Workspace = one contractual relationship.")] = None,
    x_actor_user_id: Annotated[str | None, Header(description="Backend user id of the actor.")] = None,
    x_actor_party_role: Annotated[str | None, Header(description="customer | vendor | system")] = None,
    x_permissions: Annotated[str | None, Header(description="Comma-separated permissions granted by the backend, e.g. contracts:read,contracts:analyze")] = None,
    x_correlation_id: Annotated[str | None, Header(description="End-to-end correlation id (falls back to X-Request-ID).")] = None,
) -> RequestContext:
    settings = get_settings()
    token = settings.ai_service_token.get_secret_value() if settings.ai_service_token else None
    verify_service_token(credentials.credentials if credentials else None, token, settings.service_token_required)
    try:
        role = PartyRole((x_actor_party_role or "").strip().lower())
    except ValueError as exc:
        raise AuthenticationError("X-Actor-Party-Role must be customer, vendor or system.") from exc
    return RequestContext(
        tenant_id=validate_identifier("X-Tenant-ID", x_tenant_id),
        workspace_id=validate_identifier("X-Workspace-ID", x_workspace_id),
        actor_user_id=validate_identifier("X-Actor-User-ID", x_actor_user_id),
        actor_party_role=role,
        permissions=parse_permissions(x_permissions),
        correlation_id=x_correlation_id or request_id_ctx.get(),
    )


Context = Annotated[RequestContext, Depends(get_context)]
