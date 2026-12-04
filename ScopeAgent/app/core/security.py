"""Trusted request context and permission model.

The backend authenticates users and decides what they may do. It forwards that
decision to this service as headers on every call; this service never sees user
credentials. Two checks happen here:

1. **Service authentication** - the bearer token proves the caller is the
   backend (constant-time comparison).
2. **Authorization** - the forwarded permissions are enforced *before* any data
   is retrieved and *before* any LLM context is built. Tenant and workspace are
   applied as mandatory filters on every query by the repositories.
"""

from __future__ import annotations

import hmac
import re
from dataclasses import dataclass, field
from enum import Enum

from app.core.exceptions import AuthenticationError, PermissionDeniedError

_ID_PATTERN = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.:\-]{0,127}$")


class Permission(str, Enum):
    CONTRACTS_ANALYZE = "contracts:analyze"
    CONTRACTS_READ = "contracts:read"
    CONTRACTS_PROPOSE_CHANGES = "contracts:propose_changes"
    CONVERSATIONS_READ = "conversations:read"
    FINANCIALS_READ = "financials:read"
    AMENDMENTS_READ = "amendments:read"
    AMENDMENTS_RECORD_DECISION = "amendments:record_decision"
    INPUTS_PROCESS = "inputs:process"
    JOBS_READ = "jobs:read"


class PartyRole(str, Enum):
    CUSTOMER = "customer"
    VENDOR = "vendor"
    #: Backend system actor (e.g. reprocessing after approval). Sees shared
    #: data and both parties' private data only when explicitly permitted.
    SYSTEM = "system"


@dataclass(frozen=True)
class RequestContext:
    """Identity and authority for one request, as asserted by the backend."""

    tenant_id: str
    workspace_id: str
    actor_user_id: str
    actor_party_role: PartyRole
    permissions: frozenset[Permission] = field(default_factory=frozenset)
    correlation_id: str = "-"

    def has(self, permission: Permission) -> bool:
        return permission in self.permissions

    def require(self, *permissions: Permission) -> None:
        missing = [p.value for p in permissions if p not in self.permissions]
        if missing:
            raise PermissionDeniedError(
                "The actor lacks the permissions required for this operation.",
                details={"missing_permissions": missing},
            )

    @property
    def visible_party_roles(self) -> tuple[str, ...]:
        """Owner roles whose *private* sources this actor may see.

        Shared sources are always visible inside the workspace. A party never
        sees the other party's private sources.
        """
        if self.actor_party_role is PartyRole.SYSTEM:
            return (PartyRole.CUSTOMER.value, PartyRole.VENDOR.value, PartyRole.SYSTEM.value)
        return (self.actor_party_role.value,)


def validate_identifier(name: str, value: str | None) -> str:
    if not value or not _ID_PATTERN.match(value):
        raise AuthenticationError(
            f"Missing or malformed trusted context header for {name}.",
            details={"field": name},
        )
    return value


def parse_permissions(raw: str | None) -> frozenset[Permission]:
    if not raw:
        return frozenset()
    granted: set[Permission] = set()
    for token in raw.split(","):
        token = token.strip()
        if not token:
            continue
        try:
            granted.add(Permission(token))
        except ValueError:
            # Unknown permissions are ignored rather than rejected so the
            # backend can roll out new permissions ahead of this service.
            continue
    return frozenset(granted)


def verify_service_token(presented: str | None, expected: str | None, required: bool) -> None:
    if not required:
        return
    if not expected:
        raise AuthenticationError(
            "AI_SERVICE_TOKEN is not configured; refusing all calls in this environment."
        )
    if not presented or not hmac.compare_digest(presented.encode(), expected.encode()):
        raise AuthenticationError("Invalid or missing service token.")
