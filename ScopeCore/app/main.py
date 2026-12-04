"""ScopeCore: a minimal FastAPI app.

Run with: uv run uvicorn app.main:app --reload
"""

from datetime import UTC, datetime

from fastapi import FastAPI

from app import __version__
from app.config import get_settings


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(title=settings.app_name, version=__version__)

    @app.get("/health", tags=["meta"])
    def health() -> dict[str, str]:
        return {"status": "ok", "service": settings.app_name}

    @app.get("/version", tags=["meta"])
    def version() -> dict[str, str]:
        return {
            "version": __version__,
            "environment": settings.environment,
            "time": datetime.now(UTC).isoformat(),
        }

    return app


app = create_app()
