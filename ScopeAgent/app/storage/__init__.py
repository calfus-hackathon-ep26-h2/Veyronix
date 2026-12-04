"""Object storage access.

Original files are owned by the backend and live in object storage. This
service reads them by key and never overwrites them. It writes only into its
own ``ai-intake/`` prefix, used to hand inline uploads to background jobs.
"""

from __future__ import annotations

import hashlib
from functools import lru_cache
from pathlib import Path
from typing import Protocol

from app.core.config import get_settings
from app.core.exceptions import ConflictError, NotFoundError, ValidationError

INTAKE_PREFIX = "ai-intake/"


class ObjectStorage(Protocol):
    def get(self, key: str) -> bytes: ...

    def put_intake(self, tenant_id: str, data: bytes, suffix: str = "") -> str: ...


class LocalObjectStorage:
    """Filesystem-backed storage for local development and tests.

    An S3/GCS implementation provides the same two methods (planned)."""

    def __init__(self, root: Path) -> None:
        self.root = root.resolve()

    def _path(self, key: str) -> Path:
        if not key or key.startswith("/") or "\x00" in key:
            raise ValidationError("Invalid storage key.")
        path = (self.root / key).resolve()
        if self.root not in path.parents:
            raise ValidationError("Storage key escapes the storage root.")
        return path

    def get(self, key: str) -> bytes:
        path = self._path(key)
        if not path.is_file():
            raise NotFoundError("Object not found in storage.", details={"storage_key": key})
        return path.read_bytes()

    def put_intake(self, tenant_id: str, data: bytes, suffix: str = "") -> str:
        digest = hashlib.sha256(data).hexdigest()
        key = f"{INTAKE_PREFIX}{tenant_id}/{digest}{suffix}"
        path = self._path(key)
        if path.exists():
            if path.read_bytes() != data:
                raise ConflictError("Intake object collision.")
            return key
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return key


@lru_cache
def get_storage() -> ObjectStorage:
    return LocalObjectStorage(get_settings().storage_local_root)
