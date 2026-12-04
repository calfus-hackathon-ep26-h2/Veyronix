"""Engine and session management.

Synchronous SQLAlchemy 2.0 + psycopg 3. Endpoints are plain ``def`` functions,
which FastAPI runs in its thread pool; CPU-heavy document work (PDF parsing,
OCR, transcription) would block an event loop anyway, so async drivers would
add complexity without throughput gains at this stage.
"""

from __future__ import annotations

from collections.abc import Iterator
from contextlib import contextmanager
from functools import lru_cache

from sqlalchemy import Engine, create_engine, text
from sqlalchemy.orm import Session, sessionmaker

from app.core.config import get_settings
from app.core.exceptions import DependencyUnavailableError


def normalise_url(url: str) -> str:
    """Accept postgres:// and postgresql:// URLs and pin the psycopg 3 driver."""
    for prefix in ("postgres://", "postgresql://"):
        if url.startswith(prefix):
            return "postgresql+psycopg://" + url[len(prefix):]
    return url


@lru_cache
def get_engine() -> Engine:
    settings = get_settings()
    if not settings.database_url:
        raise DependencyUnavailableError(
            "DATABASE_URL is not configured. Contract intelligence endpoints need PostgreSQL with pgvector.",
            details={"dependency": "database"},
        )
    return create_engine(
        normalise_url(settings.database_url),
        pool_size=settings.database_pool_size,
        pool_pre_ping=True,
        echo=settings.database_echo,
        future=True,
    )


@lru_cache
def get_sessionmaker() -> sessionmaker[Session]:
    return sessionmaker(bind=get_engine(), expire_on_commit=False, autoflush=False)


@contextmanager
def session_scope() -> Iterator[Session]:
    """Transactional scope: commit on success, roll back on any exception."""
    session = get_sessionmaker()()
    try:
        yield session
        session.commit()
    except Exception:
        session.rollback()
        raise
    finally:
        session.close()


def get_db() -> Iterator[Session]:
    """FastAPI dependency."""
    with session_scope() as session:
        yield session


def check_database() -> dict[str, object]:
    """Readiness probe: connectivity, pgvector, and migration head."""
    engine = get_engine()
    with engine.connect() as conn:
        conn.execute(text("SELECT 1"))
        vector = conn.execute(
            text("SELECT extversion FROM pg_extension WHERE extname = 'vector'")
        ).scalar()
        try:
            revision = conn.execute(text("SELECT version_num FROM public.alembic_version")).scalar()
        except Exception:  # table missing => migrations never ran
            revision = None
    return {"connected": True, "pgvector": vector, "migration_revision": revision}


def reset_engine_cache() -> None:
    get_sessionmaker.cache_clear()
    get_engine.cache_clear()
