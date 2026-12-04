"""PDF: native text + tables via pdfplumber; per-page OCR fallback for scans."""

from __future__ import annotations

import io

from app.core.config import get_settings
from app.core.exceptions import ProcessingError
from app.core.logging import get_logger
from app.domain.documents import InputType, NormalizedDocument, SegmentKind, TableBlock
from app.ingestion.base import DocumentBuilder, RawInput
from app.providers.registry import get_ocr

logger = get_logger(__name__)


class PDFAdapter:
    name = "pdf.pdfplumber"
    version = "1.0"
    input_type = InputType.PDF

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool:
        return detected is InputType.PDF

    def extract(self, raw: RawInput) -> NormalizedDocument:
        import pdfplumber

        settings = get_settings()
        builder = DocumentBuilder()
        warnings: list[str] = []
        ocr_pages = 0
        try:
            pdf = pdfplumber.open(io.BytesIO(raw.content or b""))
        except Exception as exc:  # pdfminer raises a variety of types
            raise ProcessingError("The PDF could not be opened.", details={"error": str(exc)[:200]}) from exc

        with pdf:
            page_count = len(pdf.pages)
            for page_no, page in enumerate(pdf.pages, start=1):
                text = page.extract_text(x_tolerance=1.5, y_tolerance=3) or ""
                if len(text.strip()) >= settings.ocr_min_text_chars_per_page:
                    for line in text.splitlines():
                        builder.add(line, SegmentKind.LINE, page_number=page_no, confidence=0.99)
                    for table in page.extract_tables() or []:
                        rows = [[(c or "").strip() for c in row] for row in table if any(row)]
                        if rows:
                            builder.tables.append(TableBlock(page_number=page_no, rows=rows))
                    continue
                # Too little native text: scanned page.
                ocr = get_ocr()
                if not ocr.available:
                    warnings.append(f"page {page_no}: no extractable text and no OCR engine available")
                    continue
                image = page.to_image(resolution=200).original
                lines = ocr.recognize(image)
                ocr_pages += 1
                for line in lines:
                    builder.add(line.text, SegmentKind.LINE, page_number=page_no, confidence=line.confidence)
                if not lines:
                    warnings.append(f"page {page_no}: OCR found no text")

        if not builder.segments:
            raise ProcessingError("No text could be extracted from the PDF.", details={"warnings": warnings})
        return builder.build(
            raw, InputType.PDF, extractor=self.name + ("+ocr" if ocr_pages else ""), extractor_version=self.version,
            page_count=page_count, ocr_applied=ocr_pages > 0, warnings=warnings,
            metadata={"ocr_pages": ocr_pages},
        )
