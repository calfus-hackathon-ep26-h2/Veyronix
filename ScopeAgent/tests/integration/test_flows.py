"""End-to-end data flows A-D through the HTTP API against PostgreSQL + pgvector.

A. Initial contract upload and analysis
B. Voice note (transcript) -> change proposal -> backend decision -> new version
C. Text message -> change proposal
D. Historical question answered from contract + conversations + amendments
"""

from __future__ import annotations

import base64
from decimal import Decimal

import pytest
from fastapi.testclient import TestClient

from tests.conftest import drain_jobs, make_headers
from tests.fixtures import builders
from tests.fixtures.corpus import RENOVATION_CONTRACT, REVISED_QUOTATION, VOICE_NOTE_SCRIPT

pytestmark = pytest.mark.integration
V1 = "/api/v1/contracts"


def upload(api: TestClient, h: dict, contract_id: str = "c-100", version: int = 1, text: str = RENOVATION_CONTRACT,
           proposal_id: str | None = None, mode: str = "sync", **extra_headers: str):  # type: ignore[no-untyped-def]
    body = {"contract_id": contract_id, "title": "Renovation", "processing_mode": mode,
            "version": {"version_number": version, "amendment_proposal_id": proposal_id},
            "document": {"content_base64": base64.b64encode(builders.make_pdf(text)).decode(), "filename": "contract.pdf"}}
    return api.post(f"{V1}/analyze", json=body, headers={**h, **extra_headers})


def voice_turns() -> list[dict]:
    return [{"speaker": "Dana (customer)", "text": s.strip() + ".", "start_ms": i * 3000, "end_ms": i * 3000 + 2800}
            for i, s in enumerate(VOICE_NOTE_SCRIPT.split(". ")) if s.strip()]


# ------------------------------------------------------------------ Flow A
def test_flow_a_initial_upload(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    r = upload(api, h)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["version_number"] == 1
    assert Decimal(body["metadata"]["contract_value"]) == Decimal("48000.00")
    assert {p["role"] for p in body["parties"]} == {"customer", "vendor"}
    assert all(c["page_start"] for c in body["clauses"]), "every clause carries a page number"
    assert body["quality"]["evidence_items"] == body["quality"]["evidence_validated"]

    again = api.get(f"{V1}/c-100/analysis", headers=h)
    assert again.status_code == 200 and again.json()["analysis_id"] == body["analysis_id"]


def test_flow_a_version_rules(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    assert upload(api, h).status_code == 200
    dup = upload(api, h)
    assert dup.status_code == 409, "approved versions are immutable"
    no_proposal = upload(api, h, version=2)
    assert no_proposal.status_code == 409, "v2 needs an approved proposal"


# ------------------------------------------------------------------ Flow B
def test_flow_b_voice_note_to_new_version(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant, role="customer")
    assert upload(api, h).status_code == 200
    r = api.post(f"{V1}/changes/propose", headers=h, json={
        "contract_id": "c-100", "source_type": "voice_note", "input": {"turns": voice_turns()}})
    assert r.status_code == 201, r.text
    proposal = r.json()
    assert proposal["status"] == "proposed" and proposal["base_version_number"] == 1
    by_clause = {(c["change_type"], c["original_clause_number"]) for c in proposal["changes"]}
    assert {("add_scope", "2.1"), ("extend_deadline", "5.4"), ("increase_amount", "4.2"), ("remove_scope", "2.1")} <= by_clause
    assert Decimal(proposal["total_financial_delta"]) == Decimal("2700.00")
    for change in proposal["changes"]:
        for ev in change["supporting_evidence"]:
            if ev["source_type"] == "voice_note":
                assert ev["start_ms"] is not None and ev["speaker"]

    # The contract did not change: the AI never edits approved terms.
    analysis = api.get(f"{V1}/c-100/analysis", headers=h).json()
    assert analysis["version_number"] == 1
    clause_42 = next(c for c in analysis["clauses"] if c["number"] == "4.2")
    assert "$18,000" in clause_42["text"]

    pid = proposal["proposal_id"]
    decided = api.post(f"{V1}/changes/{pid}/decision", headers=h,
                       json={"status": "approved", "backend_amendment_ref": "AMD-1", "decided_by": "u-1"})
    assert decided.status_code == 200 and decided.json()["status"] == "approved"
    final = api.post(f"{V1}/changes/{pid}/decision", headers=h, json={"status": "rejected"})
    assert final.status_code == 409, "terminal states are final"

    amended = RENOVATION_CONTRACT.replace("$18,000", "$20,700").replace("$48,000", "$50,700")
    v2 = upload(api, h, version=2, text=amended, proposal_id=pid)
    assert v2.status_code == 200, v2.text
    assert Decimal(v2.json()["metadata"]["contract_value"]) == Decimal("50700.00")
    v1 = api.get(f"{V1}/c-100/analysis", params={"version": 1}, headers=h).json()
    assert Decimal(v1["metadata"]["contract_value"]) == Decimal("48000.00"), "history is preserved"


def test_flow_b_rejected_proposal_never_becomes_terms(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    upload(api, h)
    pid = api.post(f"{V1}/changes/propose", headers=h, json={
        "contract_id": "c-100", "input": {"text": "Please increase the installation price by 15%."}}).json()["proposal_id"]
    api.post(f"{V1}/changes/{pid}/decision", headers=h, json={"status": "rejected"})
    r = upload(api, h, version=2, proposal_id=pid)
    assert r.status_code == 409 and r.json()["error"]["details"]["proposal_status"] == "rejected"
    listed = api.get(f"{V1}/c-100/changes", params={"status": "rejected"}, headers=h).json()
    assert [p["proposal_id"] for p in listed] == [pid]


def test_flow_b_stale_base_version_is_rejected(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    upload(api, h)
    first = api.post(f"{V1}/changes/propose", headers=h, json={
        "contract_id": "c-100", "input": {"text": "Please increase the installation price by 15%."}}).json()["proposal_id"]
    api.post(f"{V1}/changes/{first}/decision", headers=h, json={"status": "approved"})
    upload(api, h, version=2, text=RENOVATION_CONTRACT.replace("$18,000", "$20,700"), proposal_id=first)
    stale = api.post(f"{V1}/changes/propose", headers=h, json={
        "contract_id": "c-100", "base_version_number": 1, "input": {"text": "Extend the delivery deadline by one week."}})
    assert stale.status_code == 409


# ------------------------------------------------------------------ Flow C
def test_flow_c_text_message(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    upload(api, h)
    processed = api.post(f"{V1}/input/process", headers=h, json={
        "contract_id": "c-100", "source_type": "message",
        "input": {"text": "Hi Omar. Please extend the delivery deadline by two weeks because the cabinets are delayed."}})
    assert processed.status_code == 200, processed.text
    out = processed.json()
    assert out["indexed_chunks"] >= 1
    assert [s["statement_type"] for s in out["statements"]] == ["non_contractual", "proposed_amendment"]

    proposal = api.post(f"{V1}/changes/propose", headers=h,
                        json={"contract_id": "c-100", "source_id": out["source_id"]}).json()
    change = next(c for c in proposal["changes"] if c["original_clause_number"] == "5.4")
    assert change["timeline_impact"]["proposed_date"] == "2027-05-14"
    assert change["reason"] and "cabinets" in change["reason"]


def test_compare_is_a_read_only_dry_run(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    upload(api, h)
    r = api.post(f"{V1}/changes/compare", headers=h, json={
        "contract_id": "c-100", "changes": [{"action": "increase_amount", "target": "installation price", "percent": "15"}]})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["persisted"] is False
    assert Decimal(body["comparisons"][0]["financial_impact"]["proposed_amount"]) == Decimal("20700.00")
    assert api.get(f"{V1}/c-100/changes", headers=h).json() == []


# ------------------------------------------------------------------ Flow D
def test_flow_d_historical_question(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    upload(api, h)
    api.post(f"{V1}/changes/propose", headers=h, json={
        "contract_id": "c-100", "source_type": "voice_note", "input": {"turns": voice_turns()}})
    api.post(f"{V1}/input/process", headers=h, json={
        "contract_id": "c-100", "source_type": "quotation", "input": {"text": REVISED_QUOTATION}})

    r = api.post(f"{V1}/query", headers=h, json={
        "contract_id": "c-100", "question": "Why did the installation price change from the original contract?"})
    assert r.status_code == 200, r.text
    answer = r.json()
    domains = set(answer["plan"]["domains"])
    assert {"contract", "amendment"} <= domains
    assert answer["citations"] and all(c["valid"] for c in answer["citations"])
    quotes = " ".join(e["text"] for e in answer["evidence"])
    assert "$18,000" in quotes
    assert any(e["source_type"] == "voice_note" for e in answer["evidence"])


# --------------------------------------------------------- jobs & idempotency
def test_async_job_lifecycle(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    r = upload(api, h, mode="async")
    assert r.status_code == 202, r.text
    job_url = r.headers["Location"]
    assert api.get(job_url, headers=h).json()["status"] == "queued"
    assert drain_jobs() >= 1
    job = api.get(job_url, headers=h).json()
    assert job["status"] == "succeeded", job
    assert api.get(f"{V1}/c-100/analysis", headers=h).status_code == 200


def test_idempotency_key(api: TestClient, tenant: str) -> None:
    h = make_headers(tenant)
    first = upload(api, h, mode="async", **{"Idempotency-Key": "k-1"})
    second = upload(api, h, mode="async", **{"Idempotency-Key": "k-1"})
    assert first.status_code == second.status_code == 202
    assert first.headers["X-Job-ID"] == second.headers["X-Job-ID"]
    different = upload(api, h, mode="async", text=RENOVATION_CONTRACT + "\nExtra.", **{"Idempotency-Key": "k-1"})
    assert different.status_code == 409
    drain_jobs()


def test_jobs_are_tenant_scoped(api: TestClient, tenant: str) -> None:
    r = upload(api, make_headers(tenant), mode="async")
    other = make_headers(tenant + "-other")
    assert api.get(r.headers["Location"], headers=other).status_code == 404
    drain_jobs()


# ------------------------------------------------------------------ records
def test_database_rejects_mutation_of_approved_records(api: TestClient, tenant: str) -> None:
    from sqlalchemy import text
    from sqlalchemy.exc import DBAPIError

    from app.persistence.db import get_engine

    upload(api, make_headers(tenant))
    with pytest.raises(DBAPIError, match="immutable"):
        with get_engine().begin() as conn:
            conn.execute(text("UPDATE contract_intel.contract_versions SET backend_version_ref = 'x' "
                              "WHERE contract_pk IN (SELECT id FROM contract_intel.contracts WHERE tenant_id = :t)"),
                         {"t": tenant})
    with pytest.raises(DBAPIError, match="immutable"):
        with get_engine().begin() as conn:
            conn.execute(text("UPDATE documents.source_documents SET sha256 = 'x' WHERE tenant_id = :t"), {"t": tenant})


def test_readiness(api: TestClient) -> None:
    r = api.get("/ready")
    assert r.status_code == 200, r.text
