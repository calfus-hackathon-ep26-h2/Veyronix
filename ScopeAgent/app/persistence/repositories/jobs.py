"""Postgres-backed job queue with idempotency keys.

No broker: ``FOR UPDATE SKIP LOCKED`` lets any number of workers claim jobs
safely. Redis/Celery can replace this if throughput ever demands it.
"""

from __future__ import annotations

import uuid
from datetime import datetime, timedelta, timezone
from typing import Any

from sqlalchemy import select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.exceptions import ConflictError, NotFoundError
from app.core.security import RequestContext
from app.persistence.models import Job


class JobRepository:
    def __init__(self, session: Session) -> None:
        self.s = session

    def find_by_key(self, tenant_id: str, job_type: str, key: str) -> Job | None:
        return self.s.scalar(select(Job).where(Job.tenant_id == tenant_id, Job.job_type == job_type, Job.idempotency_key == key))

    def create(self, ctx: RequestContext, job_type: str, payload: dict[str, Any], request_hash: str, key: str | None,
               status: str, max_attempts: int) -> tuple[Job, bool]:
        """Returns (job, created). Reuses the job for a repeated idempotency key."""
        if key:
            existing = self.find_by_key(ctx.tenant_id, job_type, key)
            if existing:
                if existing.request_hash != request_hash:
                    raise ConflictError("Idempotency-Key was already used with a different request body.",
                                        details={"job_id": str(existing.id)})
                return existing, False
        job = Job(
            id=uuid.uuid4(), tenant_id=ctx.tenant_id, workspace_id=ctx.workspace_id, job_type=job_type, status=status,
            idempotency_key=key, request_hash=request_hash, payload=payload, context=_ctx_dict(ctx), max_attempts=max_attempts,
            attempts=1 if status == "running" else 0,
        )
        try:
            with self.s.begin_nested():
                self.s.add(job)
                self.s.flush()
        except IntegrityError:  # concurrent duplicate with the same key
            existing = self.find_by_key(ctx.tenant_id, job_type, key or "")
            if existing is None:
                raise
            if existing.request_hash != request_hash:
                raise ConflictError("Idempotency-Key was already used with a different request body.") from None
            return existing, False
        return job, True

    def get(self, ctx: RequestContext, job_id: str) -> Job:
        try:
            jid = uuid.UUID(job_id)
        except ValueError as exc:
            raise NotFoundError("Job not found.") from exc
        job = self.s.scalar(select(Job).where(Job.id == jid, Job.tenant_id == ctx.tenant_id, Job.workspace_id == ctx.workspace_id))
        if job is None:
            raise NotFoundError("Job not found.", details={"job_id": job_id})
        return job

    def claim_next(self, worker_id: str, stale_after: timedelta = timedelta(minutes=15)) -> Job | None:
        # Return jobs whose worker died to the queue.
        self.s.execute(text(
            "UPDATE ops.jobs SET status='queued', locked_at=NULL, locked_by=NULL "
            "WHERE status='running' AND locked_at < now() - make_interval(secs => :secs)"), {"secs": stale_after.total_seconds()})
        job_id = self.s.execute(text(
            "UPDATE ops.jobs SET status='running', locked_at=now(), locked_by=:w, attempts=attempts+1, updated_at=now() "
            "WHERE id = (SELECT id FROM ops.jobs WHERE status='queued' AND run_after <= now() "
            "ORDER BY created_at FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id"), {"w": worker_id}).scalar()
        return self.s.get(Job, job_id) if job_id else None

    @staticmethod
    def succeed(job: Job, result: dict[str, Any]) -> None:
        job.status, job.result, job.error = "succeeded", result, None
        job.finished_at = datetime.now(timezone.utc)
        job.locked_at = job.locked_by = None

    @staticmethod
    def fail(job: Job, error: dict[str, Any], retryable: bool) -> None:
        job.error = error
        job.locked_at = job.locked_by = None
        if retryable and job.attempts < job.max_attempts:
            job.status = "queued"
            job.run_after = datetime.now(timezone.utc) + timedelta(seconds=2 ** job.attempts * 5)
        else:
            job.status = "failed"
            job.finished_at = datetime.now(timezone.utc)


def _ctx_dict(ctx: RequestContext) -> dict[str, Any]:
    return {
        "tenant_id": ctx.tenant_id, "workspace_id": ctx.workspace_id, "actor_user_id": ctx.actor_user_id,
        "actor_party_role": ctx.actor_party_role.value, "permissions": sorted(p.value for p in ctx.permissions),
        "correlation_id": ctx.correlation_id,
    }
