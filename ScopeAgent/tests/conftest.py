"""Shared pytest fixtures."""

from __future__ import annotations

from collections.abc import Iterator

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.main import create_app


@pytest.fixture(scope="session")
def app() -> FastAPI:
    """A freshly built application instance for the test session."""
    return create_app()


@pytest.fixture
def client(app: FastAPI) -> Iterator[TestClient]:
    """Synchronous HTTP client (httpx-backed) with lifespan events running."""
    with TestClient(app) as test_client:
        yield test_client


# ---------------------------------------------------------------------------
# Database-backed fixtures (integration, security and evaluation suites)
# ---------------------------------------------------------------------------
import importlib.util  # noqa: E402
import os  # noqa: E402
import uuid  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
TEST_DB = "holdmyscope_test"
ALL_PERMISSIONS = (
    "contracts:analyze,contracts:read,contracts:propose_changes,conversations:read,financials:read,"
    "amendments:read,amendments:record_decision,inputs:process,jobs:read"
)


def _test_database_url() -> str | None:
    """TEST_DATABASE_URL, else a throwaway database on the local pgserver."""
    if url := os.environ.get("TEST_DATABASE_URL"):
        return url
    try:
        spec = importlib.util.spec_from_file_location("dev_db", ROOT / "scripts" / "dev_db.py")
        dev_db = importlib.util.module_from_spec(spec)  # type: ignore[arg-type]
        spec.loader.exec_module(dev_db)  # type: ignore[union-attr]
        import contextlib
        import io

        import logging

        with contextlib.redirect_stdout(io.StringIO()):
            dev_db.create_db(TEST_DB)
        # pgserver logs from an atexit hook, after pytest has closed its streams.
        logging.getLogger("pgserver").disabled = True
        return dev_db.url_for(TEST_DB)
    except Exception:  # noqa: BLE001 - no database available: DB tests are skipped
        return None


def _reset_caches() -> None:
    from app.core.config import get_settings
    from app.persistence.db import reset_engine_cache
    from app.providers import registry

    get_settings.cache_clear()
    reset_engine_cache()
    registry.reset()


@pytest.fixture(scope="session")
def database_url(tmp_path_factory: pytest.TempPathFactory) -> Iterator[str]:
    url = _test_database_url()
    if url is None:
        pytest.skip("No PostgreSQL+pgvector available (set TEST_DATABASE_URL or `uv sync` to get pgserver)")
    saved = {k: os.environ.get(k) for k in ("DATABASE_URL", "JOBS_WORKER_ENABLED", "STORAGE_LOCAL_ROOT", "APP_ENV")}
    os.environ.update({
        "DATABASE_URL": url,
        "JOBS_WORKER_ENABLED": "false",  # tests drive the worker explicitly
        "STORAGE_LOCAL_ROOT": str(tmp_path_factory.mktemp("object-store")),
        "APP_ENV": "test",
    })
    _reset_caches()
    from alembic import command
    from alembic.config import Config

    command.upgrade(Config(str(ROOT / "alembic.ini")), "head")
    yield url
    for k, v in saved.items():
        if v is None:
            os.environ.pop(k, None)
        else:
            os.environ[k] = v
    _reset_caches()


@pytest.fixture(scope="session")
def api(database_url: str) -> Iterator[TestClient]:
    with TestClient(create_app()) as test_client:
        yield test_client


@pytest.fixture
def tenant() -> str:
    """A fresh tenant per test, so tests never see each other's data."""
    return f"t-{uuid.uuid4().hex[:10]}"


def make_headers(tenant: str, *, workspace: str = "ws-1", actor: str = "u-1", role: str = "vendor",
                 permissions: str = ALL_PERMISSIONS, **extra: str) -> dict[str, str]:
    return {"X-Tenant-ID": tenant, "X-Workspace-ID": workspace, "X-Actor-User-ID": actor,
            "X-Actor-Party-Role": role, "X-Permissions": permissions, **extra}


def drain_jobs() -> int:
    from app.orchestration.jobs import Worker

    worker, n = Worker(poll_interval=0.01), 0
    while worker.run_once():
        n += 1
    return n
