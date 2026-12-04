"""Evidence construction and verification.

Two rules make findings traceable:

1. Evidence is built only through :func:`make_evidence`, which slices the
   normalized source text, so the quote is exact by construction.
2. Anything produced elsewhere (LLM output, client input) goes through
   :func:`verify_quote`, which locates the quote in the source text and
   rejects it if it is not there. Unverifiable findings are dropped and counted.
"""

from __future__ import annotations

import re

from app.domain.common import Evidence
from app.domain.documents import NormalizedDocument

_WS = re.compile(r"\s+")


def make_evidence(
    doc: NormalizedDocument,
    start: int,
    end: int,
    *,
    source_id: str,
    source_type: str | None = None,
    external_ref: str | None = None,
    clause_id: str | None = None,
    clause_number: str | None = None,
) -> Evidence:
    start = max(0, start)
    end = min(len(doc.text), max(start, end))
    seg = doc.segment_for_offset(start)
    return Evidence(
        source_id=source_id,
        source_type=source_type,
        external_ref=external_ref,
        quote=doc.text[start:end],
        char_start=start,
        char_end=end,
        page_number=seg.page_number if seg else None,
        clause_id=clause_id,
        clause_number=clause_number,
        start_ms=seg.start_ms if seg else None,
        end_ms=seg.end_ms if seg else None,
        speaker=seg.speaker if seg else None,
        validated=True,
    )


def sentence_span(text: str, start: int, end: int) -> tuple[int, int]:
    """Expand [start, end) to the enclosing sentence (bounded by . ; newline)."""
    left = max(text.rfind(". ", 0, start), text.rfind("\n", 0, start), text.rfind("; ", 0, start))
    left = 0 if left == -1 else left + (1 if text[left] == "\n" else 2)
    candidates = [i for i in (text.find(". ", end), text.find("\n", end), text.find("; ", end)) if i != -1]
    right = min(candidates) + 1 if candidates else len(text)
    if right > 0 and text[right - 1] in ";\n":
        right -= 1
    return left, min(right, len(text))


def locate_quote(source_text: str, quote: str) -> tuple[int, int] | None:
    """Find ``quote`` in the source, tolerating whitespace differences only."""
    if not quote.strip():
        return None
    idx = source_text.find(quote)
    if idx != -1:
        return idx, idx + len(quote)
    pattern = r"\s+".join(re.escape(part) for part in _WS.split(quote.strip()) if part)
    m = re.search(pattern, source_text)
    return (m.start(), m.end()) if m else None


def verify_quote(doc: NormalizedDocument, quote: str, **kwargs: object) -> Evidence | None:
    """Return validated evidence for ``quote`` or None if it is not in the source."""
    span = locate_quote(doc.text, quote)
    if span is None:
        return None
    return make_evidence(doc, span[0], span[1], **kwargs)  # type: ignore[arg-type]
