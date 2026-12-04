"""OCR providers for scanned PDFs and images."""

from __future__ import annotations

import shutil
import subprocess
import tempfile
from dataclasses import dataclass
from functools import cached_property
from pathlib import Path
from typing import Protocol

from PIL import Image

from app.core.exceptions import DependencyUnavailableError


@dataclass
class OCRLine:
    text: str
    confidence: float
    top: float
    left: float


class OCRProvider(Protocol):
    name: str

    @property
    def available(self) -> bool: ...

    def recognize(self, image: Image.Image) -> list[OCRLine]: ...


class NoOCRProvider:
    name = "none"

    @property
    def available(self) -> bool:
        return False

    def recognize(self, image: Image.Image) -> list[OCRLine]:
        raise DependencyUnavailableError(
            "No OCR engine is available (install the 'ocr' extra or tesseract).",
            details={"dependency": "ocr"},
        )


class RapidOCRProvider:
    """PaddleOCR models on ONNX Runtime - pip-installable, no system packages."""

    name = "rapidocr"

    @property
    def available(self) -> bool:
        try:
            import rapidocr_onnxruntime  # noqa: F401
        except ImportError:
            return False
        return True

    @cached_property
    def _engine(self):  # type: ignore[no-untyped-def]
        from rapidocr_onnxruntime import RapidOCR

        return RapidOCR()

    def recognize(self, image: Image.Image) -> list[OCRLine]:
        import numpy as np

        result, _ = self._engine(np.array(otsu_binarize(image)))
        lines: list[OCRLine] = []
        for box, text, score in result or []:
            ys = [p[1] for p in box]
            xs = [p[0] for p in box]
            lines.append(OCRLine(text=text, confidence=float(score), top=min(ys), left=min(xs)))
        return _reading_order(lines)


class TesseractProvider:
    """Uses the ``tesseract`` binary (installed in the Docker image)."""

    name = "tesseract"

    @property
    def available(self) -> bool:
        return shutil.which("tesseract") is not None

    def recognize(self, image: Image.Image) -> list[OCRLine]:
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "page.png"
            otsu_binarize(image).save(src)
            out = subprocess.run(
                ["tesseract", str(src), "stdout", "tsv"], capture_output=True, text=True, check=True, timeout=120
            ).stdout
        rows = [r.split("\t") for r in out.splitlines()[1:]]
        grouped: dict[tuple[str, str, str], list[list[str]]] = {}
        for r in rows:
            if len(r) == 12 and r[11].strip():
                grouped.setdefault((r[2], r[3], r[4]), []).append(r)
        lines = []
        for words in grouped.values():
            confs = [float(w[10]) for w in words if float(w[10]) >= 0]
            lines.append(
                OCRLine(
                    text=" ".join(w[11] for w in words),
                    confidence=(sum(confs) / len(confs) / 100) if confs else 0.5,
                    top=float(words[0][7]),
                    left=float(words[0][6]),
                )
            )
        return _reading_order(lines)


def otsu_binarize(image: Image.Image) -> Image.Image:
    """Grayscale + autocontrast + Otsu threshold.

    Removes JPEG/scan noise that otherwise makes recognisers drop the spaces
    between words ("Date:20February2027"). The threshold comes from the image's
    own histogram, so light and dark scans both work.
    """
    from PIL import ImageOps

    gray = ImageOps.autocontrast(image.convert("L"))
    hist = gray.histogram()
    total = sum(hist)
    sum_all = sum(i * h for i, h in enumerate(hist))
    sum_bg = weight_bg = 0.0
    best_t, best_var = 127, -1.0
    for t, h in enumerate(hist):
        weight_bg += h
        if weight_bg == 0 or weight_bg == total:
            continue
        sum_bg += t * h
        w_fg = total - weight_bg
        mean_bg, mean_fg = sum_bg / weight_bg, (sum_all - sum_bg) / w_fg
        var = weight_bg * w_fg * (mean_bg - mean_fg) ** 2
        if var > best_var:
            best_var, best_t = var, t
    return gray.point(lambda v: 255 if v > best_t else 0).convert("RGB")


def _reading_order(lines: list[OCRLine]) -> list[OCRLine]:
    """Top-to-bottom, then left-to-right, merging boxes on the same text row."""
    if not lines:
        return []
    lines.sort(key=lambda l: (l.top, l.left))
    rows: list[list[OCRLine]] = [[lines[0]]]
    for line in lines[1:]:
        if abs(line.top - rows[-1][0].top) < 12:
            rows[-1].append(line)
        else:
            rows.append([line])
    merged = []
    for row in rows:
        row.sort(key=lambda l: l.left)
        merged.append(
            OCRLine(
                text=" ".join(l.text for l in row),
                confidence=sum(l.confidence for l in row) / len(row),
                top=row[0].top,
                left=row[0].left,
            )
        )
    return merged
