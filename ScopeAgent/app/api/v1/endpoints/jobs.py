from __future__ import annotations

from fastapi import APIRouter

from app.api.deps import Context
from app.core.security import Permission
from app.persistence.db import session_scope
from app.persistence.repositories.jobs import JobRepository
from app.schemas.common import ErrorResponse
from app.schemas.contracts import JobStatusResponse

router = APIRouter(prefix="/jobs", tags=["Jobs"])


@router.get(
    "/{job_id}", response_model=JobStatusResponse, summary="Get the status and result of a background job",
    description="`queued` -> `running` -> `succeeded` | `failed`. Failed attempts with transient errors are retried "
                "with exponential backoff up to `max_attempts`. The result has the same shape as the synchronous "
                "response of the endpoint that created the job.\n\n**Permissions:** `jobs:read`.",
    responses={404: {"model": ErrorResponse}, 401: {"model": ErrorResponse}, 403: {"model": ErrorResponse}},
)
def get_job(job_id: str, ctx: Context) -> JobStatusResponse:
    ctx.require(Permission.JOBS_READ)
    with session_scope() as s:
        j = JobRepository(s).get(ctx, job_id)
        return JobStatusResponse(job_id=str(j.id), job_type=j.job_type, status=j.status, attempts=j.attempts,
                                 max_attempts=j.max_attempts, created_at=j.created_at, updated_at=j.updated_at,
                                 finished_at=j.finished_at, result=j.result, error=j.error)
