"""Quality gates. Thresholds are the floor for a merge, not the target."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from tests.eval.harness import run

pytestmark = pytest.mark.eval


@pytest.fixture(scope="module")
def report(api: TestClient) -> dict:
    return run(api)


def test_extraction_accuracy(report: dict) -> None:
    assert report["extraction"]["accuracy"] >= 0.95, report["extraction"]["failed"]
    assert report["extraction"]["false_risks_on_clean_contract"] == 0


def test_amendment_correctness(report: dict) -> None:
    assert report["amendments"]["accuracy"] == 1.0, report["amendments"]["failed"]


def test_citations_are_verbatim(report: dict) -> None:
    assert report["citations"]["verbatim_quote_rate"] == 1.0
    assert report["citations"]["citations_marked_valid"] == 1.0


def test_retrieval_quality(report: dict) -> None:
    r = report["retrieval"]
    assert r["mean_recall_at_k"] >= 0.8, r["per_question"]
    assert r["mrr"] >= 0.7, r["per_question"]


def test_no_unsupported_numbers(report: dict) -> None:
    assert report["hallucination"]["unsupported_number_rate"] == 0.0


def test_latency_budget(report: dict) -> None:
    lat = report["latency"]
    assert lat["analyze"]["p95_ms"] < 3000
    assert lat["query"]["p95_ms"] < 1500
