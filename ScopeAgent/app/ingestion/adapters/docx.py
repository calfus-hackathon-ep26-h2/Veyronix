"""DOCX: paragraphs (with heading styles) and tables, in document order."""

from __future__ import annotations

import io

from app.core.exceptions import ProcessingError
from app.domain.documents import InputType, NormalizedDocument, SegmentKind, TableBlock
from app.ingestion.base import DocumentBuilder, RawInput


class DOCXAdapter:
    name = "docx.python-docx"
    version = "1.0"
    input_type = InputType.DOCX

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool:
        return detected is InputType.DOCX

    def extract(self, raw: RawInput) -> NormalizedDocument:
        import docx
        from docx.table import Table
        from docx.text.paragraph import Paragraph

        try:
            document = docx.Document(io.BytesIO(raw.content or b""))
        except Exception as exc:
            raise ProcessingError("The DOCX file could not be opened.", details={"error": str(exc)[:200]}) from exc

        builder = DocumentBuilder()
        for child in document.element.body.iterchildren():
            tag = child.tag.rsplit("}", 1)[-1]
            if tag == "p":
                para = Paragraph(child, document)
                style = (para.style.name or "").lower() if para.style is not None else ""
                kind = SegmentKind.HEADING if style.startswith(("heading", "title")) else SegmentKind.PARAGRAPH
                for line in para.text.split("\n"):
                    builder.add(line, kind)
            elif tag == "tbl":
                table = Table(child, document)
                rows = [[cell.text.strip() for cell in row.cells] for row in table.rows]
                rows = [r for r in rows if any(r)]
                if rows:
                    builder.tables.append(TableBlock(rows=rows))
                    for r in rows:
                        builder.add(" | ".join(c for c in r if c), SegmentKind.TABLE_ROW)
        if not builder.segments:
            raise ProcessingError("The DOCX file contains no text.")
        return builder.build(
            raw, InputType.DOCX, extractor=self.name, extractor_version=self.version, confidence=0.99,
            warnings=["DOCX has no fixed pagination; page numbers are unavailable, paragraph offsets are exact"],
        )
