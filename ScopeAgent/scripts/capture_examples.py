"""Run flows A-D against a running service and save real request/response
pairs to docs/examples/ (used by the docs and the architecture guide).

    uv run python scripts/capture_examples.py http://localhost:8000 <AI_SERVICE_TOKEN>
"""

from __future__ import annotations

import base64
import json
import sys
import uuid
from pathlib import Path

import httpx

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from tests.fixtures.builders import make_pdf  # noqa: E402
from tests.fixtures.corpus import RENOVATION_CONTRACT, REVISED_QUOTATION, VOICE_NOTE_SCRIPT  # noqa: E402

OUT = ROOT / "docs" / "examples"


def trim(obj, depth=0):  # type: ignore[no-untyped-def]
    """Keep examples readable: shorten long lists and strings."""
    if isinstance(obj, list):
        items = [trim(x, depth + 1) for x in obj[:3]]
        return items + ([f"... {len(obj) - 3} more"] if len(obj) > 3 else [])
    if isinstance(obj, dict):
        return {k: trim(v, depth + 1) for k, v in obj.items()}
    if isinstance(obj, str) and len(obj) > 400:
        return obj[:400] + "..."
    return obj


def save(name: str, method: str, path: str, headers: dict, body, resp: httpx.Response) -> dict:  # type: ignore[no-untyped-def]
    shown_headers = {k: ("Bearer <AI_SERVICE_TOKEN>" if k == "Authorization" else v) for k, v in headers.items()}
    data = resp.json() if resp.headers.get("content-type", "").startswith("application/json") else resp.text
    record = {"request": {"method": method, "path": path, "headers": shown_headers, "body": trim(body)},
              "response": {"status": resp.status_code,
                           "headers": {k: v for k, v in resp.headers.items() if k.lower() in ("location", "x-job-id", "x-request-id")},
                           "body": trim(data)}}
    (OUT / f"{name}.json").write_text(json.dumps(record, indent=2, default=str))
    print(f"{name:32} {method} {path} -> {resp.status_code}")
    return data


def main(base: str, token: str) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    tenant = f"tenant-demo-{uuid.uuid4().hex[:6]}"
    h = {"Authorization": f"Bearer {token}", "X-Tenant-ID": tenant, "X-Workspace-ID": "ws-elm-street",
         "X-Actor-User-ID": "user-dana", "X-Actor-Party-Role": "customer", "X-Correlation-ID": "corr-demo-001",
         "X-Permissions": "contracts:analyze,contracts:read,contracts:propose_changes,conversations:read,financials:read,"
                          "amendments:read,amendments:record_decision,inputs:process,jobs:read"}
    c = httpx.Client(base_url=base, timeout=120)

    pdf_b64 = base64.b64encode(make_pdf(RENOVATION_CONTRACT)).decode()
    body = {"contract_id": "ctr-elm-street", "title": "Residential Renovation Services Agreement",
            "external_ref": "backend-doc-8812", "processing_mode": "sync",
            "version": {"version_number": 1, "backend_version_ref": "backend-ver-1"},
            "document": {"content_base64": pdf_b64, "filename": "renovation-agreement.pdf"}}
    save("A1_analyze_contract", "POST", "/api/v1/contracts/analyze", h, body, c.post("/api/v1/contracts/analyze", json=body, headers=h))
    save("A2_get_analysis", "GET", "/api/v1/contracts/ctr-elm-street/analysis", h, None,
         c.get("/api/v1/contracts/ctr-elm-street/analysis", headers=h))

    turns = [{"speaker": "Dana Whitfield", "text": s.strip().rstrip(".") + ".", "start_ms": i * 3200, "end_ms": i * 3200 + 3000}
             for i, s in enumerate(VOICE_NOTE_SCRIPT.split(". ")) if s.strip()]
    body = {"contract_id": "ctr-elm-street", "source_type": "voice_note", "external_ref": "backend-msg-5521",
            "input": {"turns": turns}, "processing_mode": "sync"}
    processed = save("B1_process_voice_note", "POST", "/api/v1/contracts/input/process", h, body,
                     c.post("/api/v1/contracts/input/process", json=body, headers=h))
    body = {"contract_id": "ctr-elm-street", "source_id": processed["source_id"]}
    proposal = save("B2_propose_changes", "POST", "/api/v1/contracts/changes/propose", h, body,
                    c.post("/api/v1/contracts/changes/propose", json=body, headers=h))
    body = {"status": "approved", "backend_amendment_ref": "backend-amd-77", "decided_by": "user-omar",
            "note": "Signed change order CO-3"}
    path = f"/api/v1/contracts/changes/{proposal['proposal_id']}/decision"
    save("B3_record_decision", "POST", path, h, body, c.post(path, json=body, headers=h))

    body = {"contract_id": "ctr-elm-street", "input": {"text": "Could we also add a 5% discount on flooring if we pay early?"},
            "source_type": "message"}
    save("C1_propose_from_message", "POST", "/api/v1/contracts/changes/propose", h, body,
         c.post("/api/v1/contracts/changes/propose", json=body, headers=h))
    body = {"contract_id": "ctr-elm-street",
            "changes": [{"action": "extend_deadline", "target": "delivery deadline", "duration_days": 21, "reason": "permit delay"}]}
    save("C2_compare_dry_run", "POST", "/api/v1/contracts/changes/compare", h, body,
         c.post("/api/v1/contracts/changes/compare", json=body, headers=h))
    save("C3_list_changes", "GET", "/api/v1/contracts/ctr-elm-street/changes", h, None,
         c.get("/api/v1/contracts/ctr-elm-street/changes", headers=h))

    body = {"contract_id": "ctr-elm-street", "source_type": "quotation", "input": {"text": REVISED_QUOTATION}}
    save("D1_process_quotation", "POST", "/api/v1/contracts/input/process", h, body,
         c.post("/api/v1/contracts/input/process", json=body, headers=h))
    body = {"contract_id": "ctr-elm-street", "question": "Why did the installation price change from the original contract?"}
    save("D2_query_history", "POST", "/api/v1/contracts/query", h, body, c.post("/api/v1/contracts/query", json=body, headers=h))

    body = {"contract_id": "ctr-async-demo", "processing_mode": "async", "version": {"version_number": 1},
            "document": {"content_base64": pdf_b64, "filename": "contract.pdf"}}
    hk = {**h, "Idempotency-Key": "upload-ctr-async-demo-v1"}
    queued = save("J1_analyze_async", "POST", "/api/v1/contracts/analyze", hk, body, c.post("/api/v1/contracts/analyze", json=body, headers=hk))
    import time

    for _ in range(60):
        job = c.get(queued["status_url"], headers=h).json()
        if job["status"] in ("succeeded", "failed"):
            break
        time.sleep(0.5)
    save("J2_job_status", "GET", queued["status_url"], h, None, c.get(queued["status_url"], headers=h))

    bad = {k: v for k, v in h.items() if k != "X-Tenant-ID"}
    save("E1_missing_context", "GET", "/api/v1/contracts/ctr-elm-street/analysis", bad, None,
         c.get("/api/v1/contracts/ctr-elm-street/analysis", headers=bad))
    ro = {**h, "X-Permissions": "contracts:read"}
    body = {"contract_id": "ctr-elm-street", "input": {"text": "Increase the deposit by 5%."}}
    save("E2_permission_denied", "POST", "/api/v1/contracts/changes/propose", ro, body,
         c.post("/api/v1/contracts/changes/propose", json=body, headers=ro))
    other = {**h, "X-Tenant-ID": "tenant-someone-else"}
    save("E3_cross_tenant_404", "GET", "/api/v1/contracts/ctr-elm-street/analysis", other, None,
         c.get("/api/v1/contracts/ctr-elm-street/analysis", headers=other))
    body = {"contract_id": "ctr-elm-street", "version": {"version_number": 2},
            "document": {"text": RENOVATION_CONTRACT}}
    save("E4_version_conflict", "POST", "/api/v1/contracts/analyze", h, body, c.post("/api/v1/contracts/analyze", json=body, headers=h))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
