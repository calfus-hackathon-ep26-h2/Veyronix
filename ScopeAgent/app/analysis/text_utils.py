"""Sentence and list splitting that preserves absolute character offsets."""

from __future__ import annotations

import re
from dataclasses import dataclass

_ABBREV = {"inc", "ltd", "co", "no", "st", "e.g", "i.e", "llc", "corp", "mr", "ms", "dr", "plc"}
_ITEM = re.compile(r"\(([a-z]|[ivx]{1,4}|\d{1,2})\)\s+")


@dataclass(frozen=True)
class Piece:
    text: str
    start: int  # absolute offset in the document
    end: int


def sentences(text: str, base: int = 0) -> list[Piece]:
    out: list[Piece] = []
    start = 0
    for m in re.finditer(r"(?<=[.;!?])\s+|\n+", text):
        chunk_end = m.start()
        prev_word = re.search(r"([A-Za-z.]+)\.$", text[start:chunk_end])
        if m.group(0).strip() == "" and "\n" not in m.group(0) and prev_word and prev_word.group(1).lower() in _ABBREV:
            continue
        _emit(text, start, chunk_end, base, out)
        start = m.end()
    _emit(text, start, len(text), base, out)
    return out


def _emit(text: str, s: int, e: int, base: int, out: list[Piece]) -> None:
    raw = text[s:e]
    stripped = raw.strip()
    if not stripped:
        return
    lead = len(raw) - len(raw.lstrip())
    out.append(Piece(stripped, base + s + lead, base + s + lead + len(stripped)))


def strip_number(piece: Piece) -> Piece:
    """Drop a leading clause number ("4.2 ") from a piece, keeping offsets exact."""
    m = re.match(r"^(?:\d{1,2}(?:\.\d{1,3})+|\d{1,2}\.)\s+", piece.text)
    if not m:
        return piece
    return Piece(piece.text[m.end():], piece.start + m.end(), piece.end)


def list_items(text: str, base: int = 0) -> list[Piece]:
    """Split "(a) x; (b) y" style enumerations into items."""
    marks = list(_ITEM.finditer(text))
    items: list[Piece] = []
    for i, m in enumerate(marks):
        end = marks[i + 1].start() if i + 1 < len(marks) else len(text)
        raw = text[m.end():end]
        stripped = raw.rstrip().rstrip(";.,").rstrip()
        if stripped.endswith(" and"):
            stripped = stripped[:-4]
        if stripped:
            items.append(Piece(stripped, base + m.end(), base + m.end() + len(stripped)))
    return items


def comma_list(text: str, base: int = 0) -> list[Piece]:
    """Split "A, B and C" into pieces."""
    pieces: list[Piece] = []
    for m in re.finditer(r"[^,]+", text):
        part = m.group(0)
        sub = re.split(r"\s+(?:and|or)\s+", part)
        offset = m.start()
        for s in sub:
            idx = text.find(s, offset)
            st = s.strip()
            if st:
                lead = s.find(st)
                pieces.append(Piece(st, base + idx + lead, base + idx + lead + len(st)))
            offset = idx + len(s)
    return pieces
