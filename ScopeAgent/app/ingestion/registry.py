"""Adapter registry: picks the adapter for an input and runs it."""

from __future__ import annotations

from app.core.exceptions import UnsupportedInputError
from app.core.logging import get_logger
from app.domain.documents import InputType, NormalizedDocument
from app.ingestion.adapters.docx import DOCXAdapter
from app.ingestion.adapters.media import AudioAdapter, ImageAdapter
from app.ingestion.adapters.pdf import PDFAdapter
from app.ingestion.adapters.text import TextAdapter, TranscriptAdapter
from app.ingestion.base import IngestionAdapter, RawInput
from app.ingestion.detect import sniff

logger = get_logger(__name__)


class AdapterRegistry:
    def __init__(self, adapters: list[IngestionAdapter] | None = None) -> None:
        self._adapters: list[IngestionAdapter] = list(adapters or [])

    def register(self, adapter: IngestionAdapter) -> None:
        """Adding a format = registering one adapter. Nothing downstream changes."""
        self._adapters.append(adapter)

    @property
    def supported_types(self) -> list[str]:
        return sorted({a.input_type.value for a in self._adapters})

    def detect(self, raw: RawInput) -> InputType | None:
        if raw.turns is not None:
            return InputType.TRANSCRIPT
        if raw.text is not None:
            return InputType.TEXT
        detected = sniff(raw.content or b"", raw.filename, raw.mime_type)
        if raw.declared_type and detected and raw.declared_type != detected:
            logger.warning(
                "Declared input type disagrees with content; trusting content",
                extra={"declared": raw.declared_type.value, "detected": detected.value},
            )
        return detected or raw.declared_type

    def process(self, raw: RawInput) -> NormalizedDocument:
        detected = self.detect(raw)
        for adapter in self._adapters:
            if adapter.can_handle(raw, detected):
                doc = adapter.extract(raw)
                logger.info(
                    "Input normalized",
                    extra={
                        "adapter": adapter.name, "input_type": doc.input_type.value,
                        "segments": len(doc.segments), "chars": len(doc.text),
                        "confidence": doc.extraction.confidence,
                    },
                )
                return doc
        raise UnsupportedInputError(
            "No adapter can process this input.",
            details={"detected_type": detected.value if detected else None, "supported": self.supported_types},
        )


def default_registry() -> AdapterRegistry:
    return AdapterRegistry(
        [TranscriptAdapter(), TextAdapter(), PDFAdapter(), DOCXAdapter(), ImageAdapter(), AudioAdapter()]
    )
