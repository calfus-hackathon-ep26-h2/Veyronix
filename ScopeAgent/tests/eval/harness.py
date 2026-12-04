"""Evaluation harness: extraction accuracy, retrieval precision/recall,
citation correctness, amendment correctness, hallucination rate, latency
and cost. Runs in-process against a real PostgreSQL + pgvector database.

Used by ``tests/eval/test_eval.py`` (thresholds) and ``scripts/run_eval.py``
(report). Gold data lives in ``tests/fixtures/corpus.py``.
"""

from __future__ import annotations

import re
import statistics
import time
import uuid
from collections.abc import Callable
from dataclasses import dataclass, field
from decimal import Decimal
from typing import Any

from fastapi.testclient import TestClient

from tests.fixtures.corpus import (
    MAINTENANCE_CONTRACT,
    MAINTENANCE_GOLD,
    RENOVATION_CONTRACT,
    RENOVATION_GOLD,
    REVISED_QUOTATION,
    VOICE_NOTE_GOLD,
    VOICE_NOTE_SCRIPT,
)

V1 = "/api/v1/contracts"
PERMS = ("contracts:analyze,contracts:read,contracts:propose_changes,conversations:read,financials:read,"
         "amendments:read,amendments:record_decision,inputs:process,jobs:read")

#: Labelled retrieval questions -> relevant contract clause numbers and/or source types.
#: Several are paraphrased so they cannot be answered by keyword overlap alone.
RETRIEVAL_SET: list[dict[str, Any]] = [
    {"q": "What is the installation price?", "clauses": {"4.2"}},
    {"q": "When is the deadline for final completion of the works?", "clauses": {"5.4"}},
    {"q": "What happens if the contractor finishes late?", "clauses": {"6.1"}},
    {"q": "How can either party end the agreement?", "clauses": {"9.1", "9.2"}},
    {"q": "How long is workmanship guaranteed?", "clauses": {"7.1"}},
    {"q": "Which work is not included in the scope?", "clauses": {"3.1"}},
    {"q": "Who must sign off on a change order?", "clauses": {"8.1", "8.2"}},
    {"q": "Which state's law governs the agreement?", "clauses": {"11.1"}},
    {"q": "How are disagreements between the parties settled?", "clauses": {"10.1", "10.2"}},
    {"q": "Within how many days must invoices be paid?", "clauses": {"4.4", "4.6"}},
    {"q": "What did the customer say in the voice note about the delivery deadline?", "sources": {"voice_note"}},
    {"q": "What does the revised quotation charge for electrical maintenance?", "sources": {"quotation"}},
]


@dataclass
class Timer:
    samples: dict[str, list[float]] = field(default_factory=dict)

    def time(self, name: str, fn: Callable[[], Any]) -> Any:
        t = time.perf_counter()
        out = fn()
        self.samples.setdefault(name, []).append((time.perf_counter() - t) * 1000)
        return out

    def summary(self) -> dict[str, dict[str, float]]:
        out = {}
        for name, xs in self.samples.items():
            xs = sorted(xs)
            out[name] = {"n": len(xs), "p50_ms": round(statistics.median(xs), 1),
                         "p95_ms": round(xs[min(len(xs) - 1, int(0.95 * len(xs)))], 1), "max_ms": round(xs[-1], 1)}
        return out


def _headers(tenant: str, role: str = "customer") -> dict[str, str]:
    return {"X-Tenant-ID": tenant, "X-Workspace-ID": "ws-eval", "X-Actor-User-ID": "u-eval",
            "X-Actor-Party-Role": role, "X-Permissions": PERMS}


def _ratio(hit: int, total: int) -> float:
    return round(hit / total, 4) if total else 1.0


# ----------------------------------------------------------------- extraction
def extraction_accuracy(analysis: dict, gold: dict) -> tuple[int, int, list[str]]:
    checks: list[tuple[str, bool]] = []
    roles = {p["role"]: p["name"] for p in analysis["parties"]}
    for role, name in gold["parties"].items():
        checks.append((f"party:{role}", roles.get(role) == name))
    m = analysis["metadata"]
    checks.append(("contract_type", m["contract_type"] == gold["contract_type"]))
    checks.append(("contract_value", m["contract_value"] is not None and Decimal(m["contract_value"]) == Decimal(gold["contract_value"])))
    checks.append(("currency", m["currency"] == gold["currency"]))
    for key in ("effective_date", "completion_date"):
        if key in gold:
            checks.append((key, m[key] == gold[key]))
    clauses = {c["number"]: c["category"] for c in analysis["clauses"]}
    for number, cat in gold.get("clause_categories", {}).items():
        checks.append((f"clause:{number}", clauses.get(number) == cat))
    deadlines = {d["due_date"] for d in analysis["deadlines"]}
    for d in gold.get("deadlines", ()):
        checks.append((f"deadline:{d}", d in deadlines))
    amounts = {str(Decimal(t["amount"]).quantize(Decimal("0.01"))) for t in analysis["financial_terms"] if t["amount"] is not None}
    for a in gold.get("line_amounts", ()):
        checks.append((f"amount:{a}", a in amounts))
    risk_cats = {r["category"] for r in analysis["risks"]}
    for c in gold.get("risk_categories", ()):
        checks.append((f"risk:{c}", c in risk_cats))
    findings_text = " ".join(f"{r['title']} {r['description']}" for r in analysis["risks"] + analysis["ambiguities"]
                             + analysis["missing_information"]).lower()
    for phrase in gold.get("ambiguous_phrases", ()):
        checks.append((f"ambiguity:{phrase}", phrase in findings_text))
    for missing in gold.get("missing_protections", ()):
        checks.append((f"missing:{missing}", missing.split("_")[-1] in findings_text))
    failed = [name for name, ok in checks if not ok]
    return len(checks) - len(failed), len(checks), failed


# ----------------------------------------------------------------- amendments
def amendment_correctness(proposal: dict) -> tuple[int, int, list[str]]:
    checks: list[tuple[str, bool]] = []
    for g in VOICE_NOTE_GOLD:
        change = next((c for c in proposal["changes"]
                       if c["change_type"] == g["action"] and c["original_clause_number"] == g["clause"]), None)
        name = f"{g['action']}@{g['clause']}"
        checks.append((name + ":found", change is not None))
        if change is None:
            continue
        if "proposed" in g:
            fi = change["financial_impact"] or {}
            checks.append((name + ":existing", Decimal(fi.get("existing_amount") or 0) == Decimal(g["existing"])))
            checks.append((name + ":proposed", Decimal(fi.get("proposed_amount") or 0) == Decimal(g["proposed"])))
            checks.append((name + ":delta", Decimal(fi.get("delta") or 0) == Decimal(g["delta"])))
        if "proposed_date" in g:
            ti = change["timeline_impact"] or {}
            checks.append((name + ":date", ti.get("proposed_date") == g["proposed_date"]))
        checks.append((name + ":draft_validated", not any(c.startswith("FAILED") for c in change["validation_checks"])))
        checks.append((name + ":has_evidence", bool(change["supporting_evidence"])))
    checks.append(("status_is_proposed", proposal["status"] == "proposed"))
    checks.append(("approvals_from_contract", {r["party_role"] for r in proposal["requires_approval_from"]} == {"customer", "vendor"}))
    failed = [n for n, ok in checks if not ok]
    return len(checks) - len(failed), len(checks), failed


# ----------------------------------------------------------------- citations
def citation_check(evidence: list[dict], sources: dict[str, str]) -> tuple[int, int]:
    """An evidence quote is correct if it appears verbatim in its source text.

    Derived records (service-generated summaries) are not quotes and are skipped.
    """
    ok = total = 0
    for e in evidence:
        if e.get("derived"):
            continue
        quote = e.get("quote")
        src = sources.get(e["source_id"])
        if not quote or src is None:
            continue
        total += 1
        ok += " ".join(quote.split()) in " ".join(src.split())
    return ok, total


_NUM = re.compile(r"(?<![\w-])\$?\d[\d,]*(?:\.\d+)?%?(?![\w-])")  # skips ids like Q-2027-014, 485bde80


def unsupported_numbers(answer: str, evidence: list[dict]) -> tuple[int, int]:
    """Numbers stated in an answer that appear in none of its evidence (hallucination proxy)."""
    pool = " ".join(e.get("text") or "" for e in evidence)
    pool_nums = {n.strip("$%,.").replace(",", "") for n in _NUM.findall(pool)}
    nums = [n.strip("$%,.").replace(",", "") for n in _NUM.findall(answer)]
    nums = [n for n in nums if n and not re.fullmatch(r"\d{1,2}(\.\d{1,3})?", n)]  # skip clause numbers like 4.2
    return sum(n not in pool_nums for n in nums), len(nums)


# ----------------------------------------------------------------- runner
def run(client: TestClient, retrieval_k: int = 5) -> dict[str, Any]:
    timer = Timer()
    tenant = f"eval-{uuid.uuid4().hex[:8]}"
    h = _headers(tenant)
    report: dict[str, Any] = {"tenant": tenant}
    sources: dict[str, str] = {}

    # Extraction accuracy
    hits = total = 0
    failures: list[str] = []
    analyses = {}
    for cid, text, gold in (("c-renovation", RENOVATION_CONTRACT, RENOVATION_GOLD), ("c-maintenance", MAINTENANCE_CONTRACT, MAINTENANCE_GOLD)):
        r = timer.time("analyze", lambda: client.post(f"{V1}/analyze", headers=h, json={
            "contract_id": cid, "version": {"version_number": 1}, "document": {"text": text}, "processing_mode": "sync"}))
        r.raise_for_status()
        a = r.json()
        analyses[cid] = a
        sources[a["source_id"]] = text
        h_, t_, f_ = extraction_accuracy(a, gold)
        hits, total = hits + h_, total + t_
        failures += [f"{cid}:{f}" for f in f_]
    report["extraction"] = {"accuracy": _ratio(hits, total), "checks": total, "failed": failures,
                            "false_risks_on_clean_contract": len(analyses["c-maintenance"]["risks"])}

    # Amendment correctness (voice note as a transcript)
    turns = [{"speaker": "Dana Whitfield", "text": s.strip().rstrip(".") + ".", "start_ms": i * 3000, "end_ms": i * 3000 + 2800}
             for i, s in enumerate(VOICE_NOTE_SCRIPT.split(". ")) if s.strip()]
    processed = timer.time("input_process", lambda: client.post(f"{V1}/input/process", headers=h, json={
        "contract_id": "c-renovation", "source_type": "voice_note", "input": {"turns": turns}}))
    processed.raise_for_status()
    voice_id = processed.json()["source_id"]
    sources[voice_id] = "\n".join(f"{t['speaker']}: {t['text']}" for t in turns)
    p = timer.time("propose", lambda: client.post(f"{V1}/changes/propose", headers=h,
                                                    json={"contract_id": "c-renovation", "source_id": voice_id}))
    p.raise_for_status()
    proposal = p.json()
    h_, t_, f_ = amendment_correctness(proposal)
    report["amendments"] = {"accuracy": _ratio(h_, t_), "checks": t_, "failed": f_}
    quote_ok, quote_total = citation_check([e for c in proposal["changes"] for e in c["supporting_evidence"]], sources)

    q = timer.time("input_process", lambda: client.post(f"{V1}/input/process", headers=h, json={
        "contract_id": "c-renovation", "source_type": "quotation", "input": {"text": REVISED_QUOTATION}}))
    q.raise_for_status()
    sources[q.json()["source_id"]] = REVISED_QUOTATION

    # Analysis citation correctness
    a = analyses["c-renovation"]
    ev = [e for x in a["risks"] + a["ambiguities"] for e in x["evidence"]]
    ev += [e for x in a["financial_terms"] + a["deadlines"] + a["obligations"] for e in x["evidence"]]
    ok, tot = citation_check(ev, sources)
    quote_ok, quote_total = quote_ok + ok, quote_total + tot

    # Retrieval precision / recall
    per_q = []
    unsupported = numbers = 0
    for item in RETRIEVAL_SET:
        r = timer.time("query", lambda: client.post(f"{V1}/query", headers=h, json={
            "contract_id": "c-renovation", "question": item["q"], "max_evidence_per_domain": retrieval_k}))
        r.raise_for_status()
        ans = r.json()
        evidence = ans["evidence"]
        if "clauses" in item:
            got = [e.get("clause_number") for e in evidence if e["domain"] == "contract"][:retrieval_k]
            relevant = item["clauses"]
        else:
            got = [e["source_type"] for e in evidence if e["domain"] != "contract"][:retrieval_k]
            relevant = item["sources"]
        tp = len({g for g in got if g in relevant})
        precision = _ratio(sum(1 for g in got if g in relevant), len(got))
        recall = _ratio(tp, len(relevant))
        rank = next((i + 1 for i, g in enumerate(got) if g in relevant), None)
        per_q.append({"question": item["q"], "precision_at_k": precision, "recall_at_k": recall,
                      "reciprocal_rank": round(1 / rank, 4) if rank else 0.0, "top": got[:3]})
        ok, tot = citation_check(evidence, sources)
        quote_ok, quote_total = quote_ok + ok, quote_total + tot
        u, n = unsupported_numbers(ans["answer"], evidence)
        unsupported, numbers = unsupported + u, numbers + n
        report.setdefault("citation_validity_flags", []).extend(c["valid"] for c in ans["citations"])

    flags = report.pop("citation_validity_flags", [])
    report["retrieval"] = {
        "k": retrieval_k, "questions": len(per_q),
        "mean_precision_at_k": round(statistics.mean(x["precision_at_k"] for x in per_q), 4),
        "mean_recall_at_k": round(statistics.mean(x["recall_at_k"] for x in per_q), 4),
        "mrr": round(statistics.mean(x["reciprocal_rank"] for x in per_q), 4),
        "per_question": per_q,
    }
    report["citations"] = {"verbatim_quote_rate": _ratio(quote_ok, quote_total), "quotes_checked": quote_total,
                           "citations_marked_valid": _ratio(sum(flags), len(flags))}
    report["hallucination"] = {"unsupported_number_rate": _ratio(unsupported, numbers) if numbers else 0.0,
                               "numbers_checked": numbers,
                               "note": "Share of numbers in answers that appear in none of the cited evidence."}
    report["latency"] = timer.summary()
    report["cost"] = {"llm_calls": 0, "estimated_usd": 0.0,
                      "note": "Deterministic mode (LLM_PROVIDER=none). With an LLM, cost = input+output tokens x provider price; "
                              "see the architecture guide, section 'Cost'."}
    return report
