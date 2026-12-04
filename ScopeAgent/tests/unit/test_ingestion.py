"""Universal input adapters: every format lands in the same normalized shape."""

from __future__ import annotations

import pytest

from app.domain.documents import InputType
from app.ingestion.base import RawInput, TranscriptTurn
from app.ingestion.registry import default_registry
from app.core.exceptions import UnsupportedInputError
from tests.fixtures import builders
from tests.fixtures.corpus import RENOVATION_CONTRACT, REVISED_QUOTATION, VOICE_NOTE_SCRIPT
from tests.helpers import normalize_bytes


def _ocr_available() -> bool:
    try:
        import rapidocr_onnxruntime  # noqa: F401
        return True
    except ImportError:
        return False


def _has(doc, phrase: str) -> bool:  # type: ignore[no-untyped-def]
    return phrase.lower() in " ".join(doc.text.split()).lower()


def test_pdf_text_layer_with_pages() -> None:
    doc = normalize_bytes(builders.make_pdf(RENOVATION_CONTRACT, lines_per_page=30), "contract.pdf")
    assert doc.input_type == InputType.PDF
    assert doc.extraction.page_count and doc.extraction.page_count >= 2
    assert not doc.extraction.ocr_applied
    assert _has(doc, "Maple Grove Holdings LLC")
    assert {s.page_number for s in doc.segments} >= {1, 2}


def test_docx_paragraphs_and_tables() -> None:
    doc = normalize_bytes(builders.make_docx(RENOVATION_CONTRACT), "contract.docx")
    assert doc.input_type == InputType.DOCX and _has(doc, "BrightBuild Contractors Inc.")
    table_doc = normalize_bytes(builders.make_docx_with_table([["Item", "Amount"], ["Installation", "$20,700"]], "Quote"), "q.docx")
    assert table_doc.tables and table_doc.tables[0].rows[1] == ["Installation", "$20,700"]


def test_content_sniffing_beats_filename() -> None:
    doc = normalize_bytes(builders.make_pdf("Hello contract world."), "looks-like.txt")
    assert doc.input_type == InputType.PDF


@pytest.mark.skipif(not _ocr_available(), reason="OCR extra not installed (uv sync --extra ocr)")
def test_scanned_pdf_uses_ocr() -> None:
    doc = normalize_bytes(builders.make_scanned_pdf(REVISED_QUOTATION), "scan.pdf")
    assert doc.extraction.ocr_applied
    assert _has(doc, "Q-2027-014") and _has(doc, "20,700")


@pytest.mark.skipif(not _ocr_available(), reason="OCR extra not installed (uv sync --extra ocr)")
def test_image_ocr() -> None:
    doc = normalize_bytes(builders.make_png("Please extend the deadline by two weeks."), "photo.png")
    assert doc.input_type == InputType.IMAGE and _has(doc, "extend the deadline")


def test_transcript_turns_keep_speakers_and_times() -> None:
    raw = RawInput(turns=[TranscriptTurn(speaker="Dana", text="Add electrical work.", start_ms=0, end_ms=1500),
                          TranscriptTurn(speaker="Omar", text="Noted.", start_ms=1500, end_ms=2000)])
    doc = default_registry().process(raw)
    assert [s.speaker for s in doc.segments] == ["Dana", "Omar"]
    assert doc.segments[1].start_ms == 1500


def test_audio_without_stt_is_a_clear_error() -> None:
    wav = builders.make_wav("hello")
    if wav is None:
        pytest.skip("macOS 'say' not available to synthesize audio")
    with pytest.raises(Exception) as exc:
        normalize_bytes(wav, "note.wav")
    assert "speech" in str(exc.value).lower() or "stt" in str(exc.value).lower()


def test_unknown_binary_is_rejected() -> None:
    with pytest.raises(UnsupportedInputError):
        normalize_bytes(b"\x00\x01\x02\x03binary-blob\xff" * 10, "blob.bin")


@pytest.mark.slow
def test_voice_note_audio_end_to_end() -> None:
    """Real speech: macOS `say` -> faster-whisper -> intent extraction with timestamps."""
    pytest.importorskip("faster_whisper", reason="audio extra not installed (uv sync --extra audio)")
    wav = builders.make_wav(VOICE_NOTE_SCRIPT)
    if wav is None:
        pytest.skip("macOS 'say' not available to synthesize audio")
    from app.changes.intent import IntentExtractor
    from app.providers import registry
    from app.providers.stt import FasterWhisperSTT

    registry.override("stt", FasterWhisperSTT())
    try:
        doc = normalize_bytes(wav, "note.wav")
    finally:
        registry.reset()
    assert doc.input_type == InputType.AUDIO and doc.extraction.duration_ms
    parsed = IntentExtractor(llm=None).extract(doc, "s", "voice_note", use_llm=False)
    actions = {r.action.value for p in parsed for r in p.requests}
    assert actions == {"add_scope", "extend_deadline", "increase_amount", "remove_scope"}
    assert all(r.evidence[0].start_ms is not None for p in parsed for r in p.requests)
