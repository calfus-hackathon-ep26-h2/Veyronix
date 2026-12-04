"""Time helpers.

Centralised so every timestamp in the system is timezone-aware UTC. Naive
datetimes are a recurring source of off-by-hours bugs once more than one
environment exists.
"""

from __future__ import annotations

from datetime import datetime, timezone


def utc_now() -> datetime:
    """Current time as a timezone-aware UTC datetime."""
    return datetime.now(tz=timezone.utc)


def to_iso(value: datetime) -> str:
    """Render a datetime as an ISO-8601 string, assuming UTC if naive."""
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc).isoformat()
