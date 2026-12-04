"""Top-level API router.

Owns version mounting. When v2 arrives, include it here alongside v1 so both
can be served from one application during the migration window.
"""

from __future__ import annotations

from fastapi import APIRouter

from app.api.v1.router import api_v1_router
from app.core.config import get_settings

settings = get_settings()

api_router = APIRouter()
api_router.include_router(api_v1_router, prefix=settings.api_v1_prefix)
