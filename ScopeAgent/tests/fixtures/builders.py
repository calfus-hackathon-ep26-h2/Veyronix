"""Builds binary fixtures (PDF, DOCX, scanned PDF, PNG, WAV) from corpus text."""

from __future__ import annotations

import io
import shutil
import subprocess
import tempfile
import textwrap
from pathlib import Path


def make_pdf(text: str, lines_per_page: int = 40) -> bytes:
    from reportlab.lib.pagesizes import A4
    from reportlab.pdfgen import canvas

    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4, invariant=1)  # deterministic bytes (no timestamp/ID)
    width, height = A4
    lines: list[str] = []
    for para in text.split("\n"):
        lines.extend(textwrap.wrap(para, 95) or [""])
    y = height - 50
    count = 0
    c.setFont("Helvetica", 9)
    for line in lines:
        if count >= lines_per_page:
            c.showPage()
            c.setFont("Helvetica", 9)
            y, count = height - 50, 0
        c.drawString(40, y, line)
        y -= 16
        count += 1
    c.save()
    return buf.getvalue()


def make_docx(text: str) -> bytes:
    import docx

    d = docx.Document()
    lines = text.strip("\n").split("\n")
    d.add_heading(lines[0], level=0)
    for line in lines[1:]:
        if line.strip() and line.strip()[0].isdigit() and line.strip().split(" ", 1)[0].endswith(".") and line.isupper():
            d.add_heading(line, level=1)
        else:
            d.add_paragraph(line)
    buf = io.BytesIO()
    d.save(buf)
    return buf.getvalue()


def make_docx_with_table(rows: list[list[str]], title: str) -> bytes:
    import docx

    d = docx.Document()
    d.add_heading(title, level=0)
    t = d.add_table(rows=0, cols=len(rows[0]))
    for r in rows:
        cells = t.add_row().cells
        for i, v in enumerate(r):
            cells[i].text = v
    buf = io.BytesIO()
    d.save(buf)
    return buf.getvalue()


def render_image(text: str, width: int = 1700) -> "Image.Image":  # type: ignore[name-defined]  # noqa: F821
    from PIL import Image, ImageDraw, ImageFont

    lines: list[str] = []
    for para in text.split("\n"):
        lines.extend(textwrap.wrap(para, 80) or [""])
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 30)
    except OSError:
        font = ImageFont.load_default(size=30)
    img = Image.new("RGB", (width, 60 + 44 * len(lines)), "white")
    draw = ImageDraw.Draw(img)
    for i, line in enumerate(lines):
        draw.text((50, 30 + 44 * i), line, fill="black", font=font)
    return img


def make_png(text: str) -> bytes:
    buf = io.BytesIO()
    render_image(text).save(buf, format="PNG")
    return buf.getvalue()


def make_scanned_pdf(text: str) -> bytes:
    """A PDF whose pages are images only - no text layer, so OCR is required."""
    img = render_image(text)
    buf = io.BytesIO()
    img.save(buf, format="PDF", resolution=150)
    return buf.getvalue()


def make_wav(text: str) -> bytes | None:
    """Synthesise speech with macOS `say` (returns None elsewhere)."""
    if shutil.which("say") is None:
        return None
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "speech.wav"
        subprocess.run(["say", "-o", str(out), "--file-format=WAVE", "--data-format=LEI16@16000", text], check=True, timeout=120)
        return out.read_bytes()
