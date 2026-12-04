"""Structured logging setup.

One configuration entry point (:func:`configure_logging`) is called during
application startup. Everything else obtains a logger via
``logging.getLogger(__name__)``.

Two formats are supported:

* ``console`` - human readable, for local development.
* ``json``    - one JSON object per line, for log shipping in deployed
  environments.

A :class:`~contextvars.ContextVar` carries the per-request correlation id so
every log line emitted while handling a request can be tied back to it without
threading an argument through every function.
"""

from __future__ import annotations

import json
import logging
import sys
from contextvars import ContextVar
from datetime import datetime, timezone
from typing import Any

from app.core.config import Settings

#: Correlation id for the request currently being handled ("-" when outside one).
request_id_ctx: ContextVar[str] = ContextVar("request_id", default="-")

_RESERVED_RECORD_KEYS = frozenset(
    logging.LogRecord("", 0, "", 0, "", None, None).__dict__
) | {"asctime", "message", "taskName"}


class RequestIdFilter(logging.Filter):
    """Attach the current correlation id to every record."""

    def filter(self, record: logging.LogRecord) -> bool:
        # Respect an id the caller passed via extra={...}; otherwise bind the
        # one for the request currently in flight.
        if not getattr(record, "request_id", None):
            record.request_id = request_id_ctx.get()
        return True


class JsonFormatter(logging.Formatter):
    """Render records as single-line JSON for machine consumption."""

    def format(self, record: logging.LogRecord) -> str:
        payload: dict[str, Any] = {
            "timestamp": datetime.fromtimestamp(
                record.created, tz=timezone.utc
            ).isoformat(),
            "level": record.levelname,
            "logger": record.name,
            "message": record.getMessage(),
            "request_id": getattr(record, "request_id", "-"),
        }
        if record.exc_info:
            payload["exception"] = self.formatException(record.exc_info)

        # Promote any extra={...} fields the caller supplied.
        for key, value in record.__dict__.items():
            if key not in _RESERVED_RECORD_KEYS and key not in payload:
                payload[key] = value

        return json.dumps(payload, default=str)


_CONSOLE_FORMAT = "%(asctime)s | %(levelname)-8s | %(request_id)s | %(name)s | %(message)s"


def configure_logging(settings: Settings) -> None:
    """Install handlers/formatters on the root logger. Idempotent."""
    handler = logging.StreamHandler(stream=sys.stdout)
    handler.addFilter(RequestIdFilter())

    if settings.log_format == "json":
        handler.setFormatter(JsonFormatter())
    else:
        handler.setFormatter(
            logging.Formatter(fmt=_CONSOLE_FORMAT, datefmt="%Y-%m-%dT%H:%M:%S%z")
        )

    root = logging.getLogger()
    for existing in list(root.handlers):  # avoid duplicate lines on reload
        root.removeHandler(existing)
    root.addHandler(handler)
    root.setLevel(settings.log_level)

    # Uvicorn ships its own handlers; let records propagate to ours instead
    # so the whole process logs in one consistent format.
    for name in ("uvicorn", "uvicorn.error", "uvicorn.access"):
        uvicorn_logger = logging.getLogger(name)
        uvicorn_logger.handlers.clear()
        uvicorn_logger.propagate = True


def get_logger(name: str) -> logging.Logger:
    """Convenience accessor so modules need not import ``logging`` directly."""
    return logging.getLogger(name)
