"""The normalized document: the one representation every input becomes."""

from __future__ import annotations

from datetime import datetime
from enum import Enum

from pydantic import Field

from app.domain.common import DomainModel


class InputType(str, Enum):
    TEXT = "text"            # inline plain text
    TXT = "txt"              # .txt / .md file
    PDF = "pdf"
    DOCX = "docx"
    IMAGE = "image"          # png / jpg / tiff / webp scans or photos
    AUDIO = "audio"          # voice notes, call recordings
    TRANSCRIPT = "transcript"  # pre-transcribed, speaker-attributed turns


class SourceType(str, Enum):
    CONTRACT = "contract"
    AMENDMENT = "amendment"
    QUOTATION = "quotation"
    INVOICE = "invoice"
    VOICE_NOTE = "voice_note"
    MESSAGE = "message"
    MEETING_TRANSCRIPT = "meeting_transcript"
    SUPPORTING_DOCUMENT = "supporting_document"

    @property
    def domain(self) -> str:
        if self in (SourceType.CONTRACT, SourceType.AMENDMENT):
            return "contract"
        if self in (SourceType.QUOTATION, SourceType.INVOICE):
            return "financial"
        if self in (SourceType.VOICE_NOTE, SourceType.MESSAGE, SourceType.MEETING_TRANSCRIPT):
            return "conversation"
        return "contract"


class Visibility(str, Enum):
    SHARED = "shared"     # visible to every party in the workspace
    PRIVATE = "private"   # visible only to the owning party


class SegmentKind(str, Enum):
    HEADING = "heading"
    PARAGRAPH = "paragraph"
    LINE = "line"
    TABLE_ROW = "table_row"
    UTTERANCE = "utterance"


class Segment(DomainModel):
    seq: int = Field(ge=0)
    kind: SegmentKind
    text: str
    char_start: int = Field(ge=0, description="Offset into NormalizedDocument.text.")
    char_end: int = Field(ge=0)
    page_number: int | None = Field(default=None, ge=1)
    start_ms: int | None = Field(default=None, ge=0)
    end_ms: int | None = Field(default=None, ge=0)
    speaker: str | None = None
    confidence: float = Field(default=1.0, ge=0.0, le=1.0)


class TableBlock(DomainModel):
    page_number: int | None = None
    rows: list[list[str]]


class ExtractionInfo(DomainModel):
    extractor: str = Field(description="Adapter that produced the text, e.g. pdf.pdfplumber.")
    extractor_version: str
    extracted_at: datetime
    confidence: float = Field(ge=0.0, le=1.0)
    page_count: int | None = None
    duration_ms: int | None = None
    language: str | None = None
    ocr_applied: bool = False
    warnings: list[str] = Field(default_factory=list)


class NormalizedDocument(DomainModel):
    """Format-independent output of every ingestion adapter.

    ``text`` is the canonical string all evidence offsets point into. It is
    the concatenation of ``segments`` separated by newlines.
    """

    input_type: InputType
    mime_type: str | None = None
    filename: str | None = None
    sha256: str
    byte_size: int = Field(ge=0)
    text: str
    segments: list[Segment]
    tables: list[TableBlock] = Field(default_factory=list)
    extraction: ExtractionInfo
    metadata: dict[str, str | int | float | bool | None] = Field(default_factory=dict)

    def page_for_offset(self, offset: int) -> int | None:
        for seg in self.segments:
            if seg.char_start <= offset < seg.char_end + 1:
                return seg.page_number
        return None

    def segment_for_offset(self, offset: int) -> Segment | None:
        for seg in self.segments:
            if seg.char_start <= offset < seg.char_end + 1:
                return seg
        return None
