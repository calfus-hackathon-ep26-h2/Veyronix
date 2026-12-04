"""Application exception hierarchy and the handlers that render it.

Every error the API returns - expected or not - is serialised to the same
envelope, so the consuming backend only ever parses one error shape::

    {
      "error": {
        "code": "VALIDATION_ERROR",
        "message": "Request validation failed.",
        "details": {...} | null,
        "request_id": "4f2c..."
      }
    }
"""

from __future__ import annotations

from typing import Any

from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.core.logging import get_logger, request_id_ctx

logger = get_logger(__name__)


class AppError(Exception):
    """Base class for every error this service raises deliberately."""

    status_code: int = status.HTTP_500_INTERNAL_SERVER_ERROR
    code: str = "INTERNAL_ERROR"
    message: str = "An unexpected error occurred."

    def __init__(
        self,
        message: str | None = None,
        *,
        details: dict[str, Any] | None = None,
        status_code: int | None = None,
        code: str | None = None,
    ) -> None:
        self.message = message or self.message
        self.details = details
        if status_code is not None:
            self.status_code = status_code
        if code is not None:
            self.code = code
        super().__init__(self.message)


class ValidationError(AppError):
    """Input passed schema validation but failed a business rule."""

    status_code = status.HTTP_422_UNPROCESSABLE_ENTITY
    code = "VALIDATION_ERROR"
    message = "The request payload failed validation."


class NotFoundError(AppError):
    """A referenced resource does not exist."""

    status_code = status.HTTP_404_NOT_FOUND
    code = "NOT_FOUND"
    message = "The requested resource was not found."


class UpstreamServiceError(AppError):
    """A downstream dependency (LLM, STT, ...) failed or timed out."""

    status_code = status.HTTP_502_BAD_GATEWAY
    code = "UPSTREAM_SERVICE_ERROR"
    message = "An upstream service failed to respond."


class AuthenticationError(AppError):
    """The caller is not the trusted backend, or trusted context is malformed."""

    status_code = status.HTTP_401_UNAUTHORIZED
    code = "UNAUTHENTICATED"
    message = "Service authentication failed."


class PermissionDeniedError(AppError):
    """The actor (as asserted by the backend) lacks a required permission."""

    status_code = status.HTTP_403_FORBIDDEN
    code = "PERMISSION_DENIED"
    message = "The actor is not permitted to perform this operation."


class ConflictError(AppError):
    """The request conflicts with current state (stale version, reused key...)."""

    status_code = status.HTTP_409_CONFLICT
    code = "CONFLICT"
    message = "The request conflicts with the current state."


class UnsupportedInputError(AppError):
    """No ingestion adapter can handle the supplied input."""

    status_code = status.HTTP_415_UNSUPPORTED_MEDIA_TYPE
    code = "UNSUPPORTED_INPUT"
    message = "The input type is not supported."


class ProcessingError(AppError):
    """Input was accepted but could not be processed (e.g. unreadable file)."""

    status_code = status.HTTP_422_UNPROCESSABLE_ENTITY
    code = "PROCESSING_FAILED"
    message = "The input could not be processed."


class DependencyUnavailableError(AppError):
    """A required dependency (database, STT engine...) is not available."""

    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    code = "DEPENDENCY_UNAVAILABLE"
    message = "A required dependency is unavailable."


class FeatureNotImplementedError(AppError):
    """A scaffolded endpoint whose real implementation is still pending.

    Raised by service placeholders that cannot return a sensible stub. The
    501 status tells the calling backend "this contract exists, the engine
    does not yet" - distinct from a 404 for an unknown route.
    """

    status_code = status.HTTP_501_NOT_IMPLEMENTED
    code = "NOT_IMPLEMENTED"
    message = "This capability is scaffolded but not implemented yet."


def _error_response(
    status_code: int,
    code: str,
    message: str,
    details: Any | None = None,
) -> JSONResponse:
    return JSONResponse(
        status_code=status_code,
        content={
            "error": {
                "code": code,
                "message": message,
                "details": details,
                "request_id": request_id_ctx.get(),
            }
        },
    )


def register_exception_handlers(app: FastAPI) -> None:
    """Attach the handlers to the application instance."""

    @app.exception_handler(AppError)
    async def _handle_app_error(_: Request, exc: AppError) -> JSONResponse:
        logger.warning(
            "Handled application error: %s", exc.message,
            extra={"error_code": exc.code, "status_code": exc.status_code},
        )
        return _error_response(exc.status_code, exc.code, exc.message, exc.details)

    @app.exception_handler(RequestValidationError)
    async def _handle_request_validation(
        _: Request, exc: RequestValidationError
    ) -> JSONResponse:
        logger.info("Request validation failed", extra={"errors": exc.errors()})
        return _error_response(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "VALIDATION_ERROR",
            "Request validation failed.",
            # jsonable via FastAPI's own encoder-friendly structures
            [
                {
                    "location": list(err.get("loc", [])),
                    "message": err.get("msg", ""),
                    "type": err.get("type", ""),
                }
                for err in exc.errors()
            ],
        )

    @app.exception_handler(StarletteHTTPException)
    async def _handle_http_exception(
        _: Request, exc: StarletteHTTPException
    ) -> JSONResponse:
        return _error_response(
            exc.status_code,
            f"HTTP_{exc.status_code}",
            str(exc.detail),
        )

    @app.exception_handler(Exception)
    async def _handle_unexpected(_: Request, exc: Exception) -> JSONResponse:
        # Log the traceback, but never leak internals to the caller.
        logger.exception("Unhandled exception: %s", exc)
        return _error_response(
            status.HTTP_500_INTERNAL_SERVER_ERROR,
            "INTERNAL_ERROR",
            "An unexpected error occurred.",
        )
