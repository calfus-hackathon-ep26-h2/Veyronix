"""Clause and section segmentation over a NormalizedDocument.

Recognises the numbering conventions real contracts use ("4.", "4.1", "4.1.2",
"Article IV", "Section 4.1", "Clause 7") and falls back to paragraph-level
clauses for unnumbered documents. Every clause's text is an exact slice of the
normalized document text, so its offsets are valid evidence.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from app.domain.documents import NormalizedDocument, Segment, SegmentKind

_SECTION = re.compile(r"^(?:(?:ARTICLE|SECTION|PART)\s+)?(?P<num>\d{1,2}|[IVXLC]{1,6})[.):]?\s+(?P<title>[A-Z][A-Z0-9 &,/'()\-]{2,80})$")
_CLAUSE = re.compile(r"^(?:(?:Section|Clause)\s+)?(?P<num>\d{1,2}(?:\.\d{1,3}){1,3})[.)]?\s+(?P<body>\S.*)$")
_BARE_HEADING = re.compile(r"^[A-Z][A-Z0-9 &,/'()\-]{3,80}$")
_SIGNATURE = re.compile(r"^(?:signed|signature|for and on behalf of|in witness whereof)\b", re.IGNORECASE)


@dataclass
class RawClause:
    key: str
    number: str | None
    heading: str | None
    parent_number: str | None
    segments: list[Segment] = field(default_factory=list)

    @property
    def char_start(self) -> int:
        return self.segments[0].char_start

    @property
    def char_end(self) -> int:
        return self.segments[-1].char_end

    @property
    def pages(self) -> tuple[int | None, int | None]:
        pages = [s.page_number for s in self.segments if s.page_number is not None]
        return (min(pages), max(pages)) if pages else (None, None)


@dataclass
class Segmentation:
    title: str | None
    clauses: list[RawClause]
    numbered: bool


def segment_document(doc: NormalizedDocument) -> Segmentation:
    segs = doc.segments
    title = None
    if segs and (_BARE_HEADING.match(segs[0].text) or segs[0].kind is SegmentKind.HEADING) and len(segs[0].text) < 120:
        title = segs[0].text.title() if segs[0].text.isupper() else segs[0].text

    numbered_hits = sum(1 for s in segs if _CLAUSE.match(s.text) or _SECTION.match(s.text))
    if numbered_hits < 3:
        return Segmentation(title, _paragraph_clauses(segs, title is not None), numbered=False)

    clauses: list[RawClause] = []
    section_num: str | None = None
    section_title: str | None = None
    current: RawClause | None = None
    preamble = RawClause("cl-preamble", None, "Preamble", None)
    signatures = RawClause("cl-signatures", None, "Signatures", None)
    in_signatures = False

    for idx, seg in enumerate(segs):
        text = seg.text
        if idx == 0 and title:
            continue
        if _SIGNATURE.match(text) or in_signatures:
            in_signatures = True
            signatures.segments.append(seg)
            continue
        sec = _SECTION.match(text)
        cl = _CLAUSE.match(text)
        if sec and not cl:
            section_num, section_title = sec.group("num"), sec.group("title").strip().title()
            current = RawClause(f"cl-{section_num}", section_num, section_title, None, [seg])
            clauses.append(current)
            continue
        if cl:
            num = cl.group("num")
            parent = num.split(".")[0]
            heading = section_title if parent == section_num else None
            # A section heading with no body of its own is folded into its first clause.
            if clauses and clauses[-1].number == parent and len(clauses[-1].segments) == 1:
                clauses.pop()
                current = RawClause(f"cl-{num}", num, heading, parent, [])
                current.segments.append(seg)
                current.heading_segment = None  # type: ignore[attr-defined]
            else:
                current = RawClause(f"cl-{num}", num, heading, parent, [seg])
            clauses.append(current)
            continue
        if current is None:
            preamble.segments.append(seg)
        else:
            current.segments.append(seg)

    out = ([preamble] if preamble.segments else []) + clauses + ([signatures] if signatures.segments else [])
    return Segmentation(title, out, numbered=True)


def _paragraph_clauses(segs: list[Segment], skip_first: bool) -> list[RawClause]:
    clauses: list[RawClause] = []
    heading: str | None = None
    for idx, seg in enumerate(segs):
        if idx == 0 and skip_first:
            continue
        if seg.kind is SegmentKind.HEADING or (_BARE_HEADING.match(seg.text) and len(seg.text) < 60):
            heading = seg.text.title() if seg.text.isupper() else seg.text
            continue
        clauses.append(RawClause(f"cl-p{len(clauses) + 1}", None, heading, None, [seg]))
    return clauses


def clause_text(doc: NormalizedDocument, clause: RawClause) -> str:
    return doc.text[clause.char_start : clause.char_end]
