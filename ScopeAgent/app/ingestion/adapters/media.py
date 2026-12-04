"""Images (OCR) and audio (speech-to-text)."""

from __future__ import annotations

import io
import tempfile
from pathlib import Path, PurePath

from app.core.exceptions import DependencyUnavailableError, ProcessingError
from app.domain.documents import InputType, NormalizedDocument, SegmentKind
from app.ingestion.base import DocumentBuilder, RawInput
from app.providers.registry import get_ocr, get_stt


class ImageAdapter:
    name = "image.ocr"
    version = "1.0"
    input_type = InputType.IMAGE

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool:
        return detected is InputType.IMAGE

    def extract(self, raw: RawInput) -> NormalizedDocument:
        from PIL import Image, ImageOps

        ocr = get_ocr()
        if not ocr.available:
            raise DependencyUnavailableError("No OCR engine is available for image input.", details={"dependency": "ocr"})
        try:
            image = ImageOps.exif_transpose(Image.open(io.BytesIO(raw.content or b"")))
        except Exception as exc:
            raise ProcessingError("The image could not be decoded.") from exc
        builder = DocumentBuilder()
        frames = getattr(image, "n_frames", 1)  # multi-page TIFF
        for idx in range(frames):
            if frames > 1:
                image.seek(idx)
            for line in ocr.recognize(image.copy()):
                builder.add(line.text, SegmentKind.LINE, page_number=idx + 1, confidence=line.confidence)
        if not builder.segments:
            raise ProcessingError("OCR found no text in the image.")
        return builder.build(
            raw, InputType.IMAGE, extractor=f"{self.name}.{ocr.name}", extractor_version=self.version,
            page_count=frames, ocr_applied=True,
        )


class AudioAdapter:
    name = "audio.stt"
    version = "1.0"
    input_type = InputType.AUDIO

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool:
        return detected is InputType.AUDIO

    def extract(self, raw: RawInput) -> NormalizedDocument:
        stt = get_stt()
        if not stt.available:
            raise DependencyUnavailableError(
                "Audio input needs a speech-to-text provider (set STT_PROVIDER).",
                details={"dependency": "speech_to_text"},
            )
        suffix = PurePath(raw.filename or "audio.wav").suffix or ".wav"
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / f"input{suffix}"
            path.write_bytes(raw.content or b"")
            transcript = stt.transcribe(path)
        builder = DocumentBuilder()
        for seg in transcript.segments:
            builder.add(
                seg.text, SegmentKind.UTTERANCE, start_ms=seg.start_ms, end_ms=seg.end_ms,
                speaker=seg.speaker or raw.metadata.get("speaker"), confidence=seg.confidence,
            )
        if not builder.segments:
            raise ProcessingError("No speech was recognised in the audio.")
        return builder.build(
            raw, InputType.AUDIO, extractor=f"{self.name}.{transcript.engine}", extractor_version=self.version,
            duration_ms=transcript.duration_ms, language=transcript.language, warnings=transcript.warnings,
        )
