"""ScopeAgent: a minimal FastAPI app.

Run with: uv run uvicorn app.main:app --reload --port 8001
"""

from fastapi import FastAPI
from pydantic import BaseModel, Field

from app import __version__
from app.config import get_settings
from app.text import stats, tidy


class TextIn(BaseModel):
    text: str = Field(max_length=10_000, examples=["  Hello   world  "])


class TextOut(BaseModel):
    tidy: str
    stats: dict[str, int]


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(title=settings.app_name, version=__version__)

    @app.get("/health", tags=["meta"])
    def health() -> dict[str, str]:
        return {"status": "ok", "service": settings.app_name}

    @app.post("/api/v1/text/stats", response_model=TextOut, tags=["text"])
    def text_stats(body: TextIn) -> TextOut:
        return TextOut(tidy=tidy(body.text), stats=stats(body.text))

    return app


app = create_app()
