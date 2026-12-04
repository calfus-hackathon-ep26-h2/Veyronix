"""Aggregates v1 endpoint modules."""

from __future__ import annotations

from fastapi import APIRouter

from app.api.v1.endpoints import contracts, conversation, health, jobs, quotations

api_v1_router = APIRouter()
api_v1_router.include_router(health.router)
api_v1_router.include_router(contracts.router)
api_v1_router.include_router(jobs.router)
# Scaffold placeholders outside the contract-intelligence scope (unchanged).
api_v1_router.include_router(conversation.router, prefix="/conversation")
api_v1_router.include_router(quotations.router, prefix="/quotations")
