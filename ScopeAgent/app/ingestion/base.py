"""Adapter contract and the builder that keeps character offsets exact."""

from __future__ import annotations

import hashlib
import re
import unicodedata
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Protocol

from app.domain.documents import (
    ExtractionInfo,
    InputType,
    NormalizedDocument,
    Segment,
    SegmentKind,
    TableBlock,
)


@dataclass
class TranscriptTurn:
    speaker: str | None
    text: str
    start_ms: int | None = None
    end_ms: int | None = None


@dataclass
class RawInput:
    """What an adapter receives. Exactly one of content/text/turns is set."""

    content: bytes | None = None
    text: str | None = None
    turns: list[TranscriptTurn] | None = None
    filename: str | None = None
    mime_type: str | None = None
    declared_type: InputType | None = None
    metadata: dict[str, str] = field(default_factory=dict)

    def raw_bytes(self) -> bytes:
        if self.content is not None:
            return self.content
        if self.text is not None:
            return self.text.encode("utf-8")
        if self.turns is not None:
            return "\n".join(f"{t.speaker or ''}: {t.text}" for t in self.turns).encode("utf-8")
        return b""


class IngestionAdapter(Protocol):
    name: str
    version: str
    input_type: InputType

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool: ...

    def extract(self, raw: RawInput) -> NormalizedDocument: ...


_WS = re.compile(r"[ \t  -​]+")


def normalize_text(text: str) -> str:
    """Unicode NFKC, unified newlines, collapsed intra-line whitespace."""
    text = unicodedata.normalize("NFKC", text).replace("\r\n", "\n").replace("\r", "\n")
    text = text.replace("‘", "'").replace("’", "'").replace("“", '"').replace("”", '"')
    return "\n".join(_WS.sub(" ", line).strip() for line in text.split("\n"))


class DocumentBuilder:
    """Accumulates segments and computes their offsets into the final text."""

    def __init__(self) -> None:
        self._parts: list[str] = []
        self._cursor = 0
        self.segments: list[Segment] = []
        self.tables: list[TableBlock] = []

    def add(
        self,
        text: str,
        kind: SegmentKind = SegmentKind.LINE,
        *,
        page_number: int | None = None,
        start_ms: int | None = None,
        end_ms: int | None = None,
        speaker: str | None = None,
        confidence: float = 1.0,
    ) -> None:
        text = normalize_text(text).strip()
        if not text:
            return
        if self._parts:
            self._parts.append("\n")
            self._cursor += 1
        start = self._cursor
        self._parts.append(text)
        self._cursor += len(text)
        self.segments.append(
            Segment(
                seq=len(self.segments),
                kind=kind,
                text=text,
                char_start=start,
                char_end=self._cursor,
                page_number=page_number,
                start_ms=start_ms,
                end_ms=end_ms,
                speaker=speaker,
                confidence=round(confidence, 4),
            )
        )

    def build(
        self,
        raw: RawInput,
        input_type: InputType,
        *,
        extractor: str,
        extractor_version: str,
        confidence: float | None = None,
        page_count: int | None = None,
        duration_ms: int | None = None,
        language: str | None = None,
        ocr_applied: bool = False,
        warnings: list[str] | None = None,
        metadata: dict | None = None,
    ) -> NormalizedDocument:
        data = raw.raw_bytes()
        text = "".join(self._parts)
        if confidence is None:
            confidence = (
                sum(s.confidence * len(s.text) for s in self.segments) / max(1, len(text)) if self.segments else 0.0
            )
        return NormalizedDocument(
            input_type=input_type,
            mime_type=raw.mime_type,
            filename=raw.filename,
            sha256=hashlib.sha256(data).hexdigest(),
            byte_size=len(data),
            text=text,
            segments=self.segments,
            tables=self.tables,
            extraction=ExtractionInfo(
                extractor=extractor,
                extractor_version=extractor_version,
                extracted_at=datetime.now(timezone.utc),
                confidence=round(min(1.0, max(0.0, confidence)), 4),
                page_count=page_count,
                duration_ms=duration_ms,
                language=language,
                ocr_applied=ocr_applied,
                warnings=warnings or [],
            ),
            metadata=metadata or {},
        )
