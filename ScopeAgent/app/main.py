"""Application entrypoint and factory.

Run locally with::

    uvicorn app.main:app --reload

The application starts with no API keys, no database and no ``.env`` file.
Swagger UI is served at ``/docs`` and the OpenAPI document at ``/openapi.json``.
"""

from __future__ import annotations

import time
import uuid
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, RedirectResponse

from app.api.router import api_router
from app.core.config import Settings, get_settings
from app.core.exceptions import register_exception_handlers
from app.core.logging import configure_logging, get_logger, request_id_ctx
from app.schemas.health import HealthResponse
from app.services.health_service import HealthService

logger = get_logger(__name__)

API_DESCRIPTION = """
AI Intelligence Layer for **HoldMyScope** - contract analysis, universal input
processing, hybrid retrieval and amendment proposals for long-lived contractual
relationships between customers and vendors.

### Who calls this service
Only the HoldMyScope **backend**. Mobile and web clients never call it directly.
Every request carries a service token (`Authorization: Bearer ...`) and trusted
context headers set by the backend after it has authenticated the user:

| Header | Meaning |
| --- | --- |
| `X-Tenant-ID` | tenant of the acting user |
| `X-Workspace-ID` | workspace = one contractual relationship |
| `X-Actor-User-ID` | backend user id |
| `X-Actor-Party-Role` | `customer`, `vendor` or `system` |
| `X-Permissions` | comma-separated grants, e.g. `contracts:read,contracts:analyze` |
| `X-Correlation-ID` | end-to-end trace id |

### What it never does
It never modifies an approved contract, never stores approval state as the
source of truth, never returns another tenant's or the other party's private
data, and never lets model output become SQL. AI output is workflow support,
not legal advice.

### Errors
All errors share one envelope: `{"error": {"code", "message", "details", "request_id"}}`.

### Long-running work
`processing_mode=auto|sync|async`. Async calls return `202` + `job_id`; poll
`GET /api/v1/jobs/{job_id}`. Send `Idempotency-Key` to make retries safe.
"""

OPENAPI_TAGS = [
    {"name": "Health", "description": "Liveness (`/health`, no dependencies) and readiness (`/ready`, checks the database)."},
    {"name": "Contract Intelligence", "description": "Contract Analyzer, Universal Input Processor, Contract Updater, Q&A."},
    {"name": "Jobs", "description": "Status of asynchronous processing."},
    {"name": "Conversation Intelligence", "description": "Scaffold placeholder (pre-dates the contract engine)."},
    {"name": "Quotation Intelligence", "description": "Scaffold placeholder (pre-dates the contract engine)."},
]


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    """Start the job worker when a database is configured; stop it on shutdown."""
    settings: Settings = app.state.settings
    logger.info(
        "Starting %s v%s", settings.app_name, settings.app_version,
        extra={"environment": settings.app_env, "integrations": settings.configured_integrations()},
    )
    worker = None
    if settings.database_url and settings.jobs_worker_enabled:
        from app.orchestration.jobs import Worker

        worker = Worker()
        worker.start()
    logger.info("Swagger UI available at %s", settings.docs_url)
    yield
    if worker:
        worker.stop()
    logger.info("Shutting down %s", settings.app_name)


def create_app(settings: Settings | None = None) -> FastAPI:
    """Build and configure the FastAPI application.

    A factory rather than a module-level singleton so tests can construct an
    isolated instance with overridden settings.
    """
    settings = settings or get_settings()
    configure_logging(settings)

    app = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        description=API_DESCRIPTION,
        summary="Scope intelligence APIs for the HoldMyScope platform.",
        openapi_tags=OPENAPI_TAGS,
        docs_url="/docs",
        redoc_url="/redoc",
        openapi_url="/openapi.json",
        lifespan=lifespan,
        contact={"name": "HoldMyScope Engineering"},
        license_info={"name": "Proprietary"},
        swagger_ui_parameters={"defaultModelsExpandDepth": 0, "docExpansion": "list"},
    )
    app.state.settings = settings

    # --- Middleware -------------------------------------------------------
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
        expose_headers=["X-Request-ID", "X-Process-Time-Ms"],
    )

    @app.middleware("http")
    async def request_context_middleware(request: Request, call_next) -> Response:
        """Assign a correlation id, time the request and log the outcome."""
        request_id = request.headers.get("X-Request-ID") or str(uuid.uuid4())
        token = request_id_ctx.set(request_id)
        started = time.perf_counter()
        try:
            try:
                response = await call_next(request)
            except Exception:
                # Registered handlers build the body; here we only record timing.
                elapsed_ms = (time.perf_counter() - started) * 1000
                logger.exception(
                    "%s %s failed after %.2fms",
                    request.method, request.url.path, elapsed_ms,
                )
                raise

            elapsed_ms = (time.perf_counter() - started) * 1000
            response.headers["X-Request-ID"] = request_id
            response.headers["X-Process-Time-Ms"] = f"{elapsed_ms:.2f}"
            logger.info(
                "%s %s -> %s (%.2fms)",
                request.method, request.url.path, response.status_code, elapsed_ms,
                extra={
                    "method": request.method,
                    "path": request.url.path,
                    "status_code": response.status_code,
                    "duration_ms": round(elapsed_ms, 2),
                },
            )
            return response
        finally:
            # Reset only after the access log is written, so the correlation
            # id is still bound when that line is emitted.
            request_id_ctx.reset(token)

    # --- Error handling ---------------------------------------------------
    register_exception_handlers(app)

    # --- Routes -----------------------------------------------------------
    app.include_router(api_router)

    @app.get(
        "/health",
        response_model=HealthResponse,
        tags=["Health"],
        summary="Service health check (unversioned alias)",
        description=(
            "Unversioned alias of `/api/v1/health`, for load balancers and "
            "container probes that expect a fixed path across API versions."
        ),
    )
    async def root_health() -> HealthResponse:
        return HealthService(settings).check()

    @app.get(
        "/ready",
        tags=["Health"],
        summary="Readiness probe",
        description="200 when PostgreSQL is reachable, pgvector is installed and migrations have run; otherwise 503. "
                    "Use for traffic routing; use `/health` for liveness.",
        responses={503: {"description": "Not ready"}},
    )
    def ready() -> JSONResponse:
        from app.persistence.db import check_database

        checks: dict[str, object] = {"database_configured": bool(settings.database_url)}
        try:
            if settings.database_url:
                checks.update(check_database())
        except Exception as exc:  # report, never raise, from a probe
            checks["error"] = type(exc).__name__
        ok = bool(checks.get("connected") and checks.get("pgvector") and checks.get("migration_revision"))
        return JSONResponse(status_code=200 if ok else 503, content={"ready": ok, "checks": checks})

    @app.get("/", include_in_schema=False)
    async def root() -> RedirectResponse:
        """Send browsers hitting the root straight to the docs."""
        return RedirectResponse(url="/docs")

    return app


#: ASGI application used by uvicorn: ``uvicorn app.main:app``
app = create_app()


if __name__ == "__main__":  # pragma: no cover - convenience entrypoint
    import uvicorn

    _settings = get_settings()
    uvicorn.run(
        "app.main:app",
        host=_settings.app_host,
        port=_settings.app_port,
        reload=_settings.debug,
        log_config=None,  # keep our own logging configuration
    )
