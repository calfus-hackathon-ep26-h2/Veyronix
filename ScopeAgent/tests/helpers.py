"""Pure helpers shared by unit, integration and evaluation tests (no DB)."""

from __future__ import annotations

from app.analysis.analyzer import ContractAnalyzer
from app.changes.context import ContractContext
from app.changes.pipeline import ChangePipeline
from app.domain.changes import ChangeProposalSet
from app.domain.contract import ContractAnalysisResult
from app.domain.documents import NormalizedDocument
from app.ingestion.base import RawInput
from app.ingestion.registry import default_registry


def normalize_text(text: str, filename: str = "input.txt") -> NormalizedDocument:
    return default_registry().process(RawInput(text=text, filename=filename))


def normalize_bytes(content: bytes, filename: str) -> NormalizedDocument:
    return default_registry().process(RawInput(content=content, filename=filename))


def analyze(text: str) -> tuple[NormalizedDocument, ContractAnalysisResult]:
    doc = normalize_text(text, "contract.txt")
    result = ContractAnalyzer().analyze(
        doc, contract_id="c-test", contract_version_id="v-test", version_number=1, source_id="src-contract", use_llm=False
    )
    return doc, result


def clause_by_number(result: ContractAnalysisResult, number: str):  # type: ignore[no-untyped-def]
    return next(c for c in result.clauses if c.number == number)


def propose(contract_text: str, message: str, source_type: str = "message") -> ChangeProposalSet:
    _, analysis = analyze(contract_text)
    ctx = ContractContext(contract_id="c-test", version_number=1, source_id="src-contract", analysis=analysis)
    doc = normalize_text(message, "message.txt")
    return ChangePipeline().propose(doc, ctx, "src-message", source_type)
