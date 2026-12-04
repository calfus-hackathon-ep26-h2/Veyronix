"""Run the evaluation suite and write reports/eval_report.{json,md}.

    uv run python scripts/run_eval.py            # uses TEST_DATABASE_URL or local pgserver
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))


def main() -> int:
    import os

    import pytest  # noqa: F401 - conftest helpers import pytest

    from tests import conftest

    url = conftest._test_database_url()
    if url is None:
        print("No database available. Set TEST_DATABASE_URL or install dev deps (pgserver).", file=sys.stderr)
        return 2
    os.environ.update({"DATABASE_URL": url, "JOBS_WORKER_ENABLED": "false", "APP_ENV": "test"})
    conftest._reset_caches()
    from alembic import command
    from alembic.config import Config

    command.upgrade(Config(str(ROOT / "alembic.ini")), "head")

    from fastapi.testclient import TestClient

    from app.main import create_app
    from tests.eval.harness import run

    with TestClient(create_app()) as client:
        report = run(client)

    out = ROOT / "reports"
    out.mkdir(exist_ok=True)
    (out / "eval_report.json").write_text(json.dumps(report, indent=2, default=str))
    lines = ["# Evaluation report", "", "| Metric | Value |", "|---|---|",
             f"| Extraction accuracy | {report['extraction']['accuracy']:.1%} ({report['extraction']['checks']} checks) |",
             f"| False risks on clean contract | {report['extraction']['false_risks_on_clean_contract']} |",
             f"| Amendment correctness | {report['amendments']['accuracy']:.1%} ({report['amendments']['checks']} checks) |",
             f"| Retrieval precision@{report['retrieval']['k']} | {report['retrieval']['mean_precision_at_k']:.1%} |",
             f"| Retrieval recall@{report['retrieval']['k']} | {report['retrieval']['mean_recall_at_k']:.1%} |",
             f"| Retrieval MRR | {report['retrieval']['mrr']:.3f} |",
             f"| Citation verbatim rate | {report['citations']['verbatim_quote_rate']:.1%} ({report['citations']['quotes_checked']} quotes) |",
             f"| Unsupported-number rate | {report['hallucination']['unsupported_number_rate']:.1%} |",
             f"| LLM cost | ${report['cost']['estimated_usd']:.2f} ({report['cost']['llm_calls']} calls) |", "",
             "| Endpoint | n | p50 ms | p95 ms |", "|---|---|---|---|"]
    lines += [f"| {k} | {v['n']} | {v['p50_ms']} | {v['p95_ms']} |" for k, v in report["latency"].items()]
    lines += ["", "## Retrieval per question", "", "| Question | P@k | R@k | RR | Top results |", "|---|---|---|---|---|"]
    lines += [f"| {q['question']} | {q['precision_at_k']:.2f} | {q['recall_at_k']:.2f} | {q['reciprocal_rank']:.2f} | {', '.join(map(str, q['top']))} |"
              for q in report["retrieval"]["per_question"]]
    (out / "eval_report.md").write_text("\n".join(lines) + "\n")
    print("\n".join(lines[:16]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
