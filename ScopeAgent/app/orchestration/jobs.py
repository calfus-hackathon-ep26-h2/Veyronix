"""Every long operation is a job.

* sync   - the job row is recorded, then executed inside the request; the
           response is the result.
* async  - the job is queued and the response is 202 with a job id; the
           background worker executes it with retries and backoff.

Both paths honour ``Idempotency-Key``: the same key + same body returns the
original outcome; the same key + a different body is a 409.
"""

from __future__ import annotations

import hashlib
import json
import socket
import threading
import time
import uuid
from collections.abc import Callable
from typing import Any

from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.exceptions import AppError
from app.core.logging import get_logger, request_id_ctx
from app.core.security import Permission, PartyRole, RequestContext
from app.persistence.db import session_scope
from app.persistence.repositories.jobs import JobRepository
from app.schemas.contracts import AnalyzeContractRequest, ProcessInputRequest, ProposeChangesRequest
from app.services.analysis import ContractAnalysisService
from app.services.changes import ChangeService
from app.services.inputs import InputProcessingService, stash_for_job

logger = get_logger(__name__)

Handler = Callable[[Session, RequestContext, dict[str, Any]], dict[str, Any]]

HANDLERS: dict[str, tuple[type[BaseModel], Handler]] = {
    "contract_analysis": (AnalyzeContractRequest,
                          lambda s, c, p: ContractAnalysisService(s).analyze(c, AnalyzeContractRequest(**p)).model_dump(mode="json")),
    "input_processing": (ProcessInputRequest,
                         lambda s, c, p: InputProcessingService(s).process(c, ProcessInputRequest(**p)).model_dump(mode="json")),
    "change_proposal": (ProposeChangesRequest,
                        lambda s, c, p: ChangeService(s).propose(c, ProposeChangesRequest(**p)).model_dump(mode="json")),
}


class JobOutcome(BaseModel):
    job_id: str
    job_type: str
    status: str
    result: dict[str, Any] | None = None
    replayed: bool = False


def request_hash(job_type: str, payload: dict[str, Any]) -> str:
    return hashlib.sha256((job_type + json.dumps(payload, sort_keys=True, default=str)).encode()).hexdigest()


def _error_dict(exc: Exception) -> dict[str, Any]:
    if isinstance(exc, AppError):
        return {"code": exc.code, "message": exc.message, "status_code": exc.status_code, "details": exc.details}
    return {"code": "INTERNAL_ERROR", "message": "Unexpected processing error.", "status_code": 500}


def _raise_stored(error: dict[str, Any]) -> None:
    raise AppError(error.get("message"), details=error.get("details"), status_code=error.get("status_code", 500),
                   code=error.get("code", "INTERNAL_ERROR"))


def submit(ctx: RequestContext, job_type: str, request: BaseModel, idempotency_key: str | None, run_async: bool) -> JobOutcome:
    payload = request.model_dump(mode="json")
    digest = request_hash(job_type, payload)
    if run_async:
        # Keep large inline bytes out of the queue table.
        field = "document" if job_type == "contract_analysis" else "input"
        inp = getattr(request, field, None)
        if inp is not None:
            payload[field] = stash_for_job(ctx, inp).model_dump(mode="json")

    with session_scope() as s:
        job, created = JobRepository(s).create(ctx, job_type, payload, digest, idempotency_key,
                                               "queued" if run_async else "running", get_settings().jobs_max_attempts)
        job_id, status, result, error = str(job.id), job.status, job.result, job.error
    if not created:
        if status == "succeeded":
            return JobOutcome(job_id=job_id, job_type=job_type, status=status, result=result, replayed=True)
        if status == "failed" and error:
            _raise_stored(error)
        return JobOutcome(job_id=job_id, job_type=job_type, status=status, replayed=True)
    if run_async:
        return JobOutcome(job_id=job_id, job_type=job_type, status="queued")
    return execute(job_id, ctx, job_type, payload)


def execute(job_id: str, ctx: RequestContext, job_type: str, payload: dict[str, Any]) -> JobOutcome:
    _, handler = HANDLERS[job_type]
    try:
        with session_scope() as s:
            result = handler(s, ctx, payload)
    except Exception as exc:
        with session_scope() as s:
            from app.persistence.models import Job

            job = s.get(Job, uuid.UUID(job_id))
            JobRepository.fail(job, _error_dict(exc), retryable=False)
        raise
    with session_scope() as s:
        from app.persistence.models import Job

        JobRepository.succeed(s.get(Job, uuid.UUID(job_id)), result)
    return JobOutcome(job_id=job_id, job_type=job_type, status="succeeded", result=result)


def context_from_dict(d: dict[str, Any]) -> RequestContext:
    perms = set()
    for p in d.get("permissions", []):
        try:
            perms.add(Permission(p))
        except ValueError:
            continue
    return RequestContext(tenant_id=d["tenant_id"], workspace_id=d["workspace_id"], actor_user_id=d["actor_user_id"],
                          actor_party_role=PartyRole(d["actor_party_role"]), permissions=frozenset(perms),
                          correlation_id=d.get("correlation_id", "-"))


class Worker:
    """In-process background worker thread. Run more replicas to scale out."""

    def __init__(self, poll_interval: float | None = None) -> None:
        self.poll = poll_interval or get_settings().jobs_poll_interval_seconds
        self.id = f"{socket.gethostname()}:{uuid.uuid4().hex[:6]}"
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        self._thread = threading.Thread(target=self._loop, name="job-worker", daemon=True)
        self._thread.start()
        logger.info("Job worker started", extra={"worker_id": self.id})

    def stop(self) -> None:
        self._stop.set()
        if self._thread:
            self._thread.join(timeout=10)

    def run_once(self) -> bool:
        with session_scope() as s:
            job = JobRepository(s).claim_next(self.id)
            if job is None:
                return False
            claimed = (str(job.id), job.job_type, dict(job.payload), dict(job.context))
        job_id, job_type, payload, ctx_d = claimed
        ctx = context_from_dict(ctx_d)
        token = request_id_ctx.set(ctx.correlation_id)
        try:
            _, handler = HANDLERS[job_type]
            with session_scope() as s:
                result = handler(s, ctx, payload)
            with session_scope() as s:
                from app.persistence.models import Job

                JobRepository.succeed(s.get(Job, uuid.UUID(job_id)), result)
            logger.info("Job succeeded", extra={"job_id": job_id, "job_type": job_type})
        except Exception as exc:  # noqa: BLE001 - every failure is recorded on the job
            retryable = not isinstance(exc, AppError) or exc.status_code >= 500
            logger.warning("Job failed", extra={"job_id": job_id, "retryable": retryable, "error": str(exc)[:300]})
            with session_scope() as s:
                from app.persistence.models import Job

                JobRepository.fail(s.get(Job, uuid.UUID(job_id)), _error_dict(exc), retryable)
        finally:
            request_id_ctx.reset(token)
        return True

    def _loop(self) -> None:
        while not self._stop.is_set():
            try:
                if not self.run_once():
                    self._stop.wait(self.poll)
            except Exception:  # pragma: no cover - keep the worker alive on DB blips
                logger.exception("Worker loop error")
                time.sleep(self.poll * 5)
