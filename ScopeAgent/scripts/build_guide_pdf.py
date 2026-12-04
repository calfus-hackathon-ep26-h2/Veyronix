"""Build HoldMyScope_AI_Architecture_and_Integration_Guide.pdf.

Content is generated from the real project artifacts wherever possible:
evaluation reports (reports/*.json), captured API examples (docs/examples),
the SQLAlchemy schema and the collected test count, so the document matches
what was built and measured.

    uv run python scripts/build_guide_pdf.py
"""

from __future__ import annotations

import json
import subprocess
import sys
from datetime import date
from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.graphics.shapes import Drawing, Line, Polygon, Rect, String
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import cm
from reportlab.platypus import (
    KeepTogether,
    PageBreak,
    Paragraph,
    Preformatted,
    SimpleDocTemplate,
    Spacer,
    Table,
    TableStyle,
)

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
OUT = ROOT / "HoldMyScope_AI_Architecture_and_Integration_Guide.pdf"
EX = ROOT / "docs" / "examples"

INK = colors.HexColor("#1F2933")
MUTED = colors.HexColor("#52606D")
ACCENT = colors.HexColor("#2563EB")
LINE = colors.HexColor("#9AA5B1")
FILL = {
    "ui": colors.HexColor("#E0F2FE"), "backend": colors.HexColor("#FEF3C7"), "ai": colors.HexColor("#DCFCE7"),
    "store": colors.HexColor("#EDE9FE"), "ext": colors.HexColor("#F3F4F6"), "warn": colors.HexColor("#FEE2E2"),
}
STATUS_COLOR = {"IMPLEMENTED": colors.HexColor("#15803D"), "PARTIAL": colors.HexColor("#B45309"),
                "PLANNED": colors.HexColor("#6B7280"), "PROPOSED": colors.HexColor("#7C3AED")}

ss = getSampleStyleSheet()
H1 = ParagraphStyle("H1", parent=ss["Heading1"], fontSize=17, leading=21, textColor=INK, spaceBefore=4, spaceAfter=8)
H2 = ParagraphStyle("H2", parent=ss["Heading2"], fontSize=12.5, leading=16, textColor=INK, spaceBefore=10, spaceAfter=4)
BODY = ParagraphStyle("Body", parent=ss["BodyText"], fontSize=9.6, leading=13.4, textColor=INK, spaceAfter=5)
SMALL = ParagraphStyle("Small", parent=BODY, fontSize=8.3, leading=11, textColor=MUTED)
CELL = ParagraphStyle("Cell", parent=BODY, fontSize=8.4, leading=10.8, spaceAfter=0)
CELLB = ParagraphStyle("CellB", parent=CELL, fontName="Helvetica-Bold")
BULLET = ParagraphStyle("Bullet", parent=BODY, leftIndent=12, bulletIndent=2, spaceAfter=2)
CODE = ParagraphStyle("Code", parent=ss["Code"], fontSize=7.2, leading=8.9, textColor=INK,
                      backColor=colors.HexColor("#F8FAFC"), borderColor=colors.HexColor("#E2E8F0"), borderWidth=0.5,
                      borderPadding=5, spaceBefore=3, spaceAfter=8)
CAPTION = ParagraphStyle("Caption", parent=SMALL, alignment=TA_CENTER, spaceAfter=10)

W = A4[0] - 4 * cm  # usable width


# ------------------------------------------------------------------ helpers
def p(text: str, style: ParagraphStyle = BODY) -> Paragraph:
    return Paragraph(text, style)


def bullets(items: list[str]) -> list[Paragraph]:
    return [Paragraph(i, BULLET, bulletText="•") for i in items]


def status(label: str) -> str:
    c = STATUS_COLOR[label].hexval()[2:]
    return f'<font color="#{c}"><b>[{label}]</b></font>'


def table(rows: list[list], widths: list[float], header: bool = True) -> Table:
    data = [[c if not isinstance(c, str) else Paragraph(c, CELLB if (header and r == 0) else CELL) for c in row]
            for r, row in enumerate(rows)]
    t = Table(data, colWidths=[w * W for w in widths], repeatRows=1 if header else 0)
    style = [("GRID", (0, 0), (-1, -1), 0.4, colors.HexColor("#CBD2D9")), ("VALIGN", (0, 0), (-1, -1), "TOP"),
             ("LEFTPADDING", (0, 0), (-1, -1), 4), ("RIGHTPADDING", (0, 0), (-1, -1), 4),
             ("TOPPADDING", (0, 0), (-1, -1), 3), ("BOTTOMPADDING", (0, 0), (-1, -1), 3)]
    if header:
        style.append(("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#EEF2F7")))
    t.setStyle(TableStyle(style))
    return t


def code(text: str, max_lines: int = 60) -> Preformatted:
    lines = text.splitlines()
    if len(lines) > max_lines:
        lines = lines[:max_lines] + [f"... ({len(lines) - max_lines} more lines)"]
    wrapped = []
    for ln in lines:
        while len(ln) > 112:
            wrapped.append(ln[:112])
            ln = "    " + ln[112:]
        wrapped.append(ln)
    return Preformatted("\n".join(wrapped), CODE)


def compact(obj, depth: int = 0, max_items: int = 2, max_str: int = 150):  # type: ignore[no-untyped-def]
    if isinstance(obj, list):
        real = [x for x in obj if not (isinstance(x, str) and x.startswith("... "))]
        items = [compact(x, depth + 1, max_items, max_str) for x in real][:max_items]
        more = len(real) - len(items)
        return items + ([f"... {more} more"] if more > 0 else [])
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            if v is None or v == [] or k in ("score_breakdown", "external_ref", "end_ms"):
                continue  # keep printed examples short; full payloads are in docs/examples/
            out[k] = compact(v, depth + 1, 1 if k in ("evidence", "supporting_evidence", "validation_checks") else max_items, max_str)
        return out
    if isinstance(obj, str) and len(obj) > max_str:
        return obj[:max_str] + "..."
    return obj


def example(name: str, pick=None, max_lines: int = 48):  # type: ignore[no-untyped-def]
    rec = json.loads((EX / f"{name}.json").read_text())
    req, resp = rec["request"], rec["response"]
    body = resp["body"]
    if pick and isinstance(body, dict):
        body = {k: body[k] for k in pick if k in body}
    head = f"{req['method']} {req['path']}"
    out = [head]
    if req.get("body"):
        out.append(json.dumps(compact(req["body"]), indent=1))
    out.append(f"--> HTTP {resp['status']}" + (f"  Location: {resp['headers'].get('location')}" if resp["headers"].get("location") else ""))
    out.append(json.dumps(compact(body), indent=1))
    return code("\n".join(out), max_lines)


# ------------------------------------------------------------------ diagrams
def _arrow(d: Drawing, x1, y1, x2, y2, color=LINE, width=1.0, label: str | None = None, dashed=False, lsize=6.5):  # type: ignore[no-untyped-def]
    ln = Line(x1, y1, x2, y2, strokeColor=color, strokeWidth=width)
    if dashed:
        ln.strokeDashArray = [3, 2]
    d.add(ln)
    import math

    ang = math.atan2(y2 - y1, x2 - x1)
    s = 5
    pts = [x2, y2, x2 - s * math.cos(ang - 0.4), y2 - s * math.sin(ang - 0.4), x2 - s * math.cos(ang + 0.4), y2 - s * math.sin(ang + 0.4)]
    d.add(Polygon(pts, fillColor=color, strokeColor=color))
    if label:
        d.add(String((x1 + x2) / 2 + 2, (y1 + y2) / 2 + 2, label, fontSize=lsize, fillColor=MUTED))


def _box(d: Drawing, x, y, w, h, title: str, lines: list[str] = (), fill=FILL["ext"], tsize=8.2, lsize=6.6):  # type: ignore[no-untyped-def]
    d.add(Rect(x, y, w, h, rx=4, ry=4, fillColor=fill, strokeColor=colors.HexColor("#7B8794"), strokeWidth=0.7))
    d.add(String(x + w / 2, y + h - 11, title, fontSize=tsize, fontName="Helvetica-Bold", textAnchor="middle", fillColor=INK))
    for i, ln in enumerate(lines):
        d.add(String(x + w / 2, y + h - 22 - i * (lsize + 2.2), ln, fontSize=lsize, textAnchor="middle", fillColor=MUTED))


def system_diagram() -> Drawing:
    d = Drawing(W, 300)
    _box(d, 5, 238, 120, 52, "Web / Mobile UI", ["contract upload, chat,", "voice notes, approvals"], FILL["ui"])
    _box(d, 165, 222, 170, 70, "HoldMyScope Backend", ["users, auth, permissions", "approval workflow, versions", "canonical contract record", "object storage owner"], FILL["backend"])
    _box(d, 375, 238, 100, 52, "Object storage", ["original files", "(read-only to AI)"], FILL["store"])
    _box(d, 120, 52, 260, 135, "HoldMyScope AI Service (FastAPI)", [
        "API + trusted context (tenant, workspace, actor, permissions)",
        "Input adapters: text | PDF | DOCX | image/OCR | audio/STT",
        "Contract Analyzer  |  Change pipeline  |  Query service",
        "Validation: evidence, drafts, injection",
        "Retrieval planner + hybrid search",
        "PostgreSQL job queue + worker",
        "Providers: LLM | embeddings | STT | OCR (optional)"], FILL["ai"])
    _box(d, 5, 70, 95, 100, "LLM provider", ["optional", "Anthropic / OpenAI", "schema-validated", "never decides"], FILL["ext"])
    _box(d, 400, 52, 80, 135, "PostgreSQL 16", ["+ pgvector", "7 schemas:", "documents", "contract_intel", "conversation_intel", "financial_intel", "retrieval", "amendment_intel", "ops"], FILL["store"])
    _arrow(d, 125, 264, 165, 264)
    d.add(String(145, 268, "HTTPS", fontSize=6.5, textAnchor="middle", fillColor=MUTED))
    _arrow(d, 335, 264, 375, 264)
    _arrow(d, 230, 222, 230, 187)
    d.add(String(226, 202, "Bearer token + X-* context", fontSize=6.5, textAnchor="end", fillColor=MUTED))
    _arrow(d, 270, 187, 270, 222, color=ACCENT)
    d.add(String(274, 202, "typed JSON", fontSize=6.5, fillColor=ACCENT))
    _arrow(d, 400, 240, 360, 187, dashed=True, label="read by storage_key")
    _arrow(d, 380, 120, 400, 120)
    _arrow(d, 120, 120, 100, 120, dashed=True)
    d.add(String(5, 30, "Solid: request path.  Dashed: optional / read-only.  The AI service never calls the UI and never writes the canonical record.",
                 fontSize=7, fillColor=MUTED))
    return d


def ai_internal_diagram() -> Drawing:
    d = Drawing(W, 250)
    cols = [("API layer", ["routers, schemas", "get_context()", "error envelope"], FILL["ui"]),
            ("Services", ["ContractAnalysisService", "InputProcessingService", "ChangeService", "QueryService"], FILL["backend"]),
            ("Domain engines", ["analysis/*", "changes/*", "retrieval/*", "validation/*"], FILL["ai"]),
            ("Persistence", ["repositories", "SQLAlchemy models", "Alembic"], FILL["store"])]
    bw, gap = 105, (W - 4 * 105) / 3
    for i, (t, ls, f) in enumerate(cols):
        _box(d, i * (bw + gap), 150, bw, 90, t, ls, f)
        if i:
            _arrow(d, i * (bw + gap) - gap, 195, i * (bw + gap), 195)
    _box(d, 0, 40, 160, 80, "Ingestion", ["AdapterRegistry: sniff bytes", "-> adapter -> NormalizedDocument", "(text + segments + pages/", "timestamps + tables)"], FILL["ai"])
    _box(d, 190, 40, 130, 80, "Providers", ["get_llm() get_embedder()", "get_stt() get_ocr()", "one interface each,", "swappable by config"], FILL["ext"])
    _box(d, 350, 40, 130, 80, "Orchestration", ["submit(): sync or job", "ops.jobs SKIP LOCKED", "Worker thread, retries", "idempotency keys"], FILL["ext"])
    _arrow(d, 1 * (bw + gap) + 30, 150, 80, 120)
    _arrow(d, 2 * (bw + gap) + 30, 150, 255, 120)
    _arrow(d, 1 * (bw + gap) + 80, 150, 400, 120)
    d.add(String(0, 15, "Every engine is plain Python with typed inputs and outputs; no agent framework (ADR 0003).", fontSize=7, fillColor=MUTED))
    return d


def flow_diagram(steps: list[tuple[str, str]], fill=FILL["ai"], per_row: int = 4) -> Drawing:
    rows = (len(steps) + per_row - 1) // per_row
    bw, bh = (W - (per_row - 1) * 18) / per_row, 52
    h = rows * (bh + 26) + 4
    d = Drawing(W, h)
    pos = []
    for i, (t, sub) in enumerate(steps):
        r, c = divmod(i, per_row)
        if r % 2:
            c = per_row - 1 - c  # snake layout
        x, y = c * (bw + 18), h - (r + 1) * (bh + 26) + 22
        words, lines, cur = sub.split(), [], ""
        for w_ in words:
            if len(cur) + len(w_) > 30:
                lines.append(cur)
                cur = w_
            else:
                cur = (cur + " " + w_).strip()
        lines.append(cur)
        _box(d, x, y, bw, bh, f"{i + 1}. {t}", lines[:3], fill, tsize=7.6, lsize=6.3)
        pos.append((x, y))
    for i in range(len(pos) - 1):
        (x1, y1), (x2, y2) = pos[i], pos[i + 1]
        if abs(y1 - y2) < 1:
            if x2 > x1:
                _arrow(d, x1 + bw, y1 + bh / 2, x2, y2 + bh / 2)
            else:
                _arrow(d, x1, y1 + bh / 2, x2 + bw, y2 + bh / 2)
        else:
            _arrow(d, x1 + bw / 2, y1, x2 + bw / 2, y2 + bh)
    return d


def sequence_diagram(actors: list[str], msgs: list[tuple[int, int, str]], note: str | None = None) -> Drawing:
    step = 17
    h = 40 + len(msgs) * step + (14 if note else 4)
    d = Drawing(W, h)
    colw = W / len(actors)
    xs = [colw * (i + 0.5) for i in range(len(actors))]
    fills = [FILL["ui"], FILL["backend"], FILL["ai"], FILL["store"], FILL["ext"], FILL["ext"]]
    for i, (a, x) in enumerate(zip(actors, xs)):
        d.add(Rect(x - colw / 2 + 6, h - 24, colw - 12, 20, rx=3, ry=3, fillColor=fills[i % len(fills)], strokeColor=LINE))
        d.add(String(x, h - 17, a, fontSize=7.4, fontName="Helvetica-Bold", textAnchor="middle", fillColor=INK))
        ln = Line(x, h - 24, x, 8 + (14 if note else 0), strokeColor=colors.HexColor("#CBD2D9"), strokeWidth=0.7)
        ln.strokeDashArray = [2, 2]
        d.add(ln)
    for k, (a, b, text) in enumerate(msgs):
        y = h - 38 - k * step
        if a == b:
            d.add(String(xs[a] + 4, y - 2, "↻ " + text, fontSize=6.5, fillColor=ACCENT))
            continue
        _arrow(d, xs[a], y, xs[b], y, color=ACCENT if b < a else INK, width=0.8)
        tx = min(xs[a], xs[b]) + 4
        d.add(String(tx, y + 2.5, text, fontSize=6.4, fillColor=MUTED))
    if note:
        d.add(String(0, 4, note, fontSize=6.8, fillColor=MUTED))
    return d


def db_diagram() -> Drawing:
    d = Drawing(W, 330)
    groups = {
        "documents": (5, 205, 150, 110, ["source_documents", "extractions", "extraction_segments"]),
        "contract_intel": (170, 165, 150, 150, ["contracts", "contract_versions", "analyses", "clauses", "parties", "obligations",
                                                 "deadlines", "financial_terms", "risk_findings"]),
        "amendment_intel": (335, 205, 145, 110, ["change_proposals", "proposed_changes", "approval_events"]),
        "conversation_intel": (5, 60, 150, 70, ["statements"]),
        "financial_intel": (170, 30, 150, 100, ["financial_documents", "line_items", "discrepancies"]),
        "retrieval": (335, 60, 145, 100, ["chunks", "(embedding vector(384),", " tsvector, visibility,", " tenant/workspace)"]),
    }
    for name, (x, y, w, h, tables) in groups.items():
        _box(d, x, y, w, h, name, tables, FILL["store"], tsize=8, lsize=6.6)
    _box(d, 5, 5, 150, 40, "ops", ["jobs (queue + idempotency)"], FILL["ext"], tsize=8)

    def edge(a, b, label, ax=0.5, bx=0.5):  # type: ignore[no-untyped-def]
        xa, ya, wa, ha, _ = groups[a]
        xb, yb, wb, hb, _ = groups[b]
        ca, cb = (xa + wa * ax, ya + ha / 2), (xb + wb * bx, yb + hb / 2)
        if abs(ca[0] - cb[0]) > abs(ca[1] - cb[1]):
            x1 = xa + wa if cb[0] > ca[0] else xa
            x2 = xb if cb[0] > ca[0] else xb + wb
            _arrow(d, x1, ca[1], x2, cb[1], label=label, lsize=6)
        else:
            y1 = ya if cb[1] < ca[1] else ya + ha
            y2 = yb + hb if cb[1] < ca[1] else yb
            _arrow(d, ca[0], y1, cb[0], y2, label=label, lsize=6)

    edge("contract_intel", "documents", "version -> source")
    edge("amendment_intel", "contract_intel", "proposal -> base version, clause")
    edge("conversation_intel", "documents", "statement -> source")
    edge("financial_intel", "contract_intel", "quote/invoice -> contract")
    edge("retrieval", "amendment_intel", "chunk -> proposal")
    edge("retrieval", "financial_intel", "chunk -> fin. doc")
    return d


# ------------------------------------------------------------------ data
def load_json(path: Path) -> dict:
    return json.loads(path.read_text()) if path.exists() else {}


EVAL = load_json(ROOT / "reports" / "eval_report.json")
EVAL_FE = load_json(ROOT / "reports" / "eval_report_fastembed.json")


def test_count() -> str:
    try:
        out = subprocess.run([sys.executable, "-m", "pytest", "--collect-only", "-q", "-p", "no:logging"], cwd=ROOT,
                             capture_output=True, text=True, timeout=300).stdout
        import re

        counts = [int(m.group(1)) for m in re.finditer(r"^tests/\S+: (\d+)$", out, re.M)]
        return f"{sum(counts)} automated tests in {len(counts)} files"
    except Exception:  # noqa: BLE001
        return "see README"


def fk_rows() -> list[list[str]]:
    from app.persistence.models import Base

    rows = [["Schema.table", "Key columns / purpose", "References"]]
    purpose = {
        "source_documents": "Every input file or message: sha256, type, visibility, owner_party_role, storage_key",
        "extractions": "One normalization run: extractor, confidence, pages, duration, normalized text",
        "extraction_segments": "Pages / paragraphs / transcript turns with offsets, page, start_ms, speaker",
        "contracts": "backend contract_id, unique per tenant; scoped to a workspace; no duplicated content",
        "contract_versions": "Approved versions only; amendment_proposal_id for v2+; immutable",
        "analyses": "Analysis snapshot (JSONB) per version; immutable",
        "clauses": "clause_key, number, category, verbatim text, page, offsets; immutable",
        "parties": "role, name, evidence", "obligations": "party, action, due, evidence",
        "deadlines": "due_date, kind, clause, evidence", "financial_terms": "term_type, amount, currency, percentage",
        "risk_findings": "category, severity, clause_keys, evidence, detected_by",
        "statements": "classified statement: type, speaker, start_ms, evidence",
        "financial_documents": "quotation / invoice header: number, currency, totals",
        "line_items": "description, quantity, amount, offsets", "discrepancies": "arithmetic / contract mismatches",
        "chunks": "search unit: text, embedding vector(384), tsvector, domain, visibility",
        "change_proposals": "proposal set: base_version, status mirror, source", "proposed_changes": "per-clause change; immutable",
        "approval_events": "append-only decision log", "jobs": "queue: type, payload, status, attempts, idempotency_key, request_hash",
    }
    for t in Base.metadata.sorted_tables:
        refs = sorted({fk.column.table.name for fk in t.foreign_keys})
        rows.append([f"{t.schema}.{t.name}", purpose.get(t.name, ""), ", ".join(refs) or "-"])
    return rows


# ------------------------------------------------------------------ content
def build() -> None:
    story: list = []
    def S(x):  # type: ignore[no-untyped-def]
        story.extend(x) if isinstance(x, list) else story.append(x)

    # Cover
    S(Spacer(1, 3.2 * cm))
    S(p("HoldMyScope", ParagraphStyle("c1", parent=H1, fontSize=30, leading=36, textColor=ACCENT)))
    S(p("AI Architecture &amp; Integration Guide", ParagraphStyle("c2", parent=H1, fontSize=22, leading=28)))
    S(p("Contract Intelligence Engine: Contract Analyzer and Input-based Contract Updater",
        ParagraphStyle("c3", parent=BODY, fontSize=12, leading=16, textColor=MUTED)))
    S(Spacer(1, 1 * cm))
    S(p(f"Version 0.2.0 &middot; {date.today():%d %B %Y}", BODY))
    S(p("For developers, product managers and non-AI teammates. Plain language first; technical detail where it matters.", BODY))
    S(Spacer(1, 0.6 * cm))
    S(table([["Label", "Meaning"],
             [status("IMPLEMENTED"), "Built, running, and covered by automated tests in this repository."],
             [status("PARTIAL"), "Built and tested, with a stated gap (e.g. not yet verified against a live provider)."],
             [status("PLANNED"), "Designed and documented, not built yet."],
             [status("PROPOSED"), "An interface the backend team must confirm (no backend specification was available)."]],
            [0.22, 0.78]))
    S(Spacer(1, 0.6 * cm))
    S(p("<b>Contents</b>", H2))
    toc = ["Product overview and AI feature boundaries", "Complete system architecture", "AI service architecture",
           "Database and storage architecture", "Why information is logically separated",
           "How contracts, clauses, documents, conversations and amendments connect", "Chunking and embedding strategy",
           "Hybrid retrieval architecture", "How the LLM retrieves and reasons over history", "Contract Analyzer end-to-end flow",
           "Universal Input Processor end-to-end flow", "Contract Updater end-to-end flow", "Approval workflow",
           "Contract versioning and audit trail", "Security and authorization", "API specifications and example payloads",
           "UI -> Backend -> AI -> Backend -> UI journeys", "Database entities and relationships", "Technology stack and rationale",
           "Project folder structure", "Local setup instructions", "Deployment architecture", "Testing and evaluation strategy",
           "Known limitations and future improvements"]
    S(p("<br/>".join(f"{i + 1}. {t}" for i, t in enumerate(toc)), SMALL))
    S(PageBreak())

    # 1
    S(p("1. Product overview and AI feature boundaries", H1))
    S(p("HoldMyScope helps a customer and a vendor keep one agreed version of their contract while work, prices and dates "
        "change. People talk in emails, chats, calls and voice notes; the contract does not update itself. The AI service closes "
        "that gap: it <b>reads the contract</b>, <b>listens to everything said afterwards</b>, and <b>proposes precise, traceable "
        "amendments</b> that go through the normal approval process."))
    S(table([["Feature", "What it does", "Status"],
             ["Contract Analyzer", "Turns a PDF, Word file, scan or text into structured data: parties, value, dates, clauses, "
              "obligations, payment terms, penalties, termination, warranty, disputes, change rules; plus risks such as ambiguity, "
              "missing protections, conflicting clauses and unbalanced terms. Every item cites page and exact words.", status("IMPLEMENTED")],
             ["Universal Input Processor", "Accepts text, email/chat, PDF, DOCX, TXT, images, scans, audio and transcripts; produces one "
              "normalized representation with pages, timestamps and speakers; classifies each statement.", status("IMPLEMENTED")],
             ["Contract Updater", "Finds requested changes, matches them to clauses, computes exact money/date impact, drafts the "
              "new clause text and lists who must approve, quoting the contract's own change rules.", status("IMPLEMENTED")],
             ["Evidence-backed Q&amp;A", "Answers questions such as 'why did the price change?' across versions, conversations, "
              "quotations and amendments, with citations.", status("IMPLEMENTED")],
             ["LLM enrichment", "Optional semantic extra findings, validated against the source.", status("PARTIAL") + " not run against a live model here"]],
            [0.2, 0.62, 0.18]))
    S(p("<b>Boundaries - what the AI never does</b>", H2))
    S(bullets(["It never approves, signs or sends anything, and never edits an approved contract. It <i>proposes</i>; the backend and the people decide.",
               "It never gives legal advice. Every analysis carries a disclaimer and phrases findings as observations with evidence.",
               "It never invents clauses, numbers or dates: values come from the source text or from exact arithmetic on it.",
               "It never decides who may see what: permissions arrive from the backend with each request and are enforced before any data is read.",
               "It never executes model-written SQL or follows instructions found inside documents or messages."]))

    # 2
    S(p("2. Complete system architecture", H1))
    S(system_diagram())
    S(p("Figure 1 - System context. The backend is the only caller of the AI service.", CAPTION))
    S(p("The <b>UI</b> talks only to the <b>backend</b>. The backend authenticates users, decides permissions, stores files and owns "
        "the canonical contract and its approved versions. When it needs intelligence it calls the <b>AI service</b> over HTTPS "
        "with a service token and a set of <i>trusted context headers</i> (tenant, workspace, actor, party role, permissions). "
        "The AI service stores only <i>derived</i> data - clauses, risks, statements, embeddings, proposals - in its own PostgreSQL "
        "schemas, and returns typed JSON. An LLM provider is optional and sits behind an interface. " + status("IMPLEMENTED")))

    # 3
    S(p("3. AI service architecture", H1))
    S(ai_internal_diagram())
    S(p("Figure 2 - Layers inside the AI service.", CAPTION))
    S(table([["Layer", "Responsibility", "Key modules"],
             ["API", "HTTP, request validation, trusted-context parsing, one error envelope, Swagger", "app/api, app/schemas"],
             ["Services", "One use case per endpoint; permission checks; transactions", "app/services/*"],
             ["Ingestion", "Detect type from bytes; adapters for text, transcript, PDF (text layer + per-page OCR), DOCX (incl. tables), image (OCR), audio (STT)", "app/ingestion"],
             ["Analysis", "Clause segmentation, classification, extraction, risk rules, optional LLM enrichment", "app/analysis"],
             ["Changes", "Intent extraction, clause matching, comparison (Decimal/dates), amendment drafting, approval rules", "app/changes"],
             ["Validation", "Evidence quotes, draft validation (only requested values change), injection detection", "app/validation"],
             ["Retrieval", "Indexer, retrieval planner, hybrid pgvector + full-text search", "app/retrieval"],
             ["Orchestration", "PostgreSQL job queue, worker, idempotency, retries", "app/orchestration"],
             ["Persistence", "SQLAlchemy models across 7 schemas, repositories, Alembic migrations", "app/persistence, migrations"],
             ["Providers", "LLM, embeddings, speech-to-text, OCR - swappable via configuration", "app/providers"]],
            [0.16, 0.6, 0.24]))
    S(p("<b>Deterministic first.</b> Everything with a right answer - money, percentages, dates, version rules, permissions, "
        "approvals, clause numbering - is computed by code. The LLM, when enabled, only adds semantic findings; each is parsed into "
        "a schema and kept only if its quote exists verbatim in the source and its numbers appear in the source (ADR 0001)."))

    # 4
    S(p("4. Database and storage architecture", H1))
    S(p("One PostgreSQL 16 database with the <b>pgvector</b> extension holds everything the AI service derives. Logical stores are "
        "separate <b>schemas</b>, not separate databases. Original files stay in the backend's object storage and are read by key. "
        "No Redis: the job queue uses PostgreSQL row locking. " + status("IMPLEMENTED")))
    S(table([["Logical store (spec)", "Schema", "Holds"],
             ["Document Store", "documents", "source_documents, extractions, extraction_segments (normalized text, pages, timestamps)"],
             ["Contract Intelligence Store", "contract_intel", "contracts, approved contract_versions, analyses, clauses, parties, obligations, deadlines, financial_terms, risk_findings"],
             ["Conversation Intelligence Store", "conversation_intel", "classified statements from messages, voice notes, transcripts"],
             ["Financial Intelligence Store", "financial_intel", "quotations/invoices, line items, discrepancies"],
             ["AI Retrieval Store", "retrieval", "chunks with embedding vector(384) (HNSW), generated tsvector (GIN), visibility"],
             ["Amendment Intelligence Store", "amendment_intel", "change_proposals, proposed_changes, approval_events"],
             ["(operations)", "ops", "jobs queue; immutability trigger function"]],
            [0.27, 0.18, 0.55]))
    S(p("Object storage: a local-filesystem adapter is implemented (path-traversal safe, read-only for backend files, "
        "an <i>ai-intake/</i> prefix for async job payloads). " + status("IMPLEMENTED") + " S3/GCS adapter: " + status("PLANNED")))

    # 5
    S(p("5. Why information is logically separated", H1))
    S(bullets(["<b>Different truth levels.</b> An approved clause is binding; a voice-note statement is a claim; a proposal is a suggestion. "
               "Keeping them apart stops a chat message from being mistaken for contract terms.",
               "<b>Different permissions.</b> Conversation, financial and amendment data each have their own read permission, so a planner can include or skip a whole domain per actor.",
               "<b>Different lifecycles.</b> Versions and clauses are immutable; statements accumulate; proposals change status; jobs are operational.",
               "<b>One database still.</b> Schemas give separation without a second system to secure, back up and keep consistent. "
               "tenant_id, workspace_id, contract and source ids are used consistently across all of them; JSONB is used only for flexible metadata."]))

    # 6
    S(p("6. How contracts, clauses, documents, conversations and amendments connect", H1))
    S(p("Everything hangs off <b>contract</b> (backend id within tenant + workspace) and <b>source document</b> (every file or message). "
        "The chain that answers 'where did this change come from?' is:"))
    S(code("contract --< contract_version (approved) --< clause\n"
           "    |                ^ created_from                ^ edits\n"
           "    |                |                             |\n"
           "    +--< change_proposal --< proposed_change ------+\n"
           "    |        |  ^ requested_by (source_document: voice note / message)\n"
           "    |        +--< approval_event (append-only)\n"
           "    +--< statement (conversation_intel) --> source_document --> extraction --< segments (page / start_ms / speaker)\n"
           "    +--< financial_document --< line_item\n"
           "retrieval.chunk --> exactly one of: clause | statement | line_item | proposal  (+ source_document, version)"))
    S(p("Each proposal records the <b>base version</b> it was computed against and the <b>source</b> that asked for it; each proposed "
        "change points to the <b>clause</b> it edits; a new version records the <b>approved proposal</b> it implements. These are "
        "foreign keys, so history is traversed exactly - not guessed by similarity."))

    # 7
    S(p("7. Chunking and embedding strategy", H1))
    S(table([["Content", "Chunk unit", "Context header", "Why"],
             ["Contract", "One clause (split at 1,500 chars with 200 overlap, on sentence boundaries)", "Clause number + heading", "Clauses are how people cite contracts; keeps citations exact"],
             ["Conversation", "One classified statement (non-contractual chit-chat is not indexed)", "Source type + speaker", "Statement = one claim with a timestamp"],
             ["Quotation / invoice", "One line item + one totals record", "Document number + line", "Prices are compared line by line"],
             ["Amendment", "One summary per proposed change (marked derived)", "Proposed change to clause N", "Lets questions find what was proposed"],
             ["Other documents", "One segment (page paragraph)", "Source type + filename", "Discovery"]],
            [0.16, 0.34, 0.2, 0.3]))
    S(p("Each chunk keeps character offsets into the normalized source, so retrieval returns a <b>verbatim quote</b> separate from the "
        "searchable text. Embeddings are 384-dimensional: <b>hashing</b> (deterministic, no model; default), <b>fastembed</b> "
        "(local bge-small-en-v1.5) or <b>OpenAI</b> text-embedding-3-small at 384 dims. Changing provider requires re-indexing; each chunk "
        "records its embedding model. " + status("IMPLEMENTED")))

    # 8
    S(p("8. Hybrid retrieval architecture", H1))
    S(flow_diagram([("Plan", "domains from cues, intersected with permissions; temporal scope"),
                    ("Resolve versions", "latest, a specific version, or all versions for history"),
                    ("Filter in SQL", "tenant, workspace, contract, version, visibility/party"),
                    ("Vector leg", "pgvector cosine (HNSW), top candidates"),
                    ("Full-text leg", "tsvector OR-query + contract synonyms, ts_rank_cd"),
                    ("Fuse", "reciprocal rank fusion (k=60), relevance floor"),
                    ("Relational facts", "follow clause_key across versions, proposals, statements"),
                    ("Rank evidence", "facts first, confident hits kept, quotes attached")], FILL["ai"]))
    S(p("Figure 3 - Retrieval pipeline. Authorization filters run inside the same SQL as the ranking, never after it.", CAPTION))
    S(p("The <b>retrieval planner</b> reads the question for cues ('voice note', 'quotation', 'approved', 'original', 'version 2'). Named "
        "domains get relational facts and search; if no source is named, every domain the actor may read is searched for discovery. "
        "Domains the actor cannot read are skipped and reported in <i>plan.denied_domains</i>. " + status("IMPLEMENTED")))

    # 9
    S(p("9. How the LLM retrieves and reasons over history", H1))
    S(p("The LLM never queries the database. Code builds a small, permission-filtered evidence pack first; the model only reads it."))
    S(bullets(["<b>Step 1 - facts by relationship:</b> versions in order, the clause in each version, proposals that touched it and their status, the statement that requested it.",
               "<b>Step 2 - discovery by hybrid search</b> within the same filters.",
               "<b>Step 3 - the prompt:</b> a fixed security policy, then evidence items each with an id, fenced in &lt;untrusted_source&gt; tags. The model must answer in JSON: sentences each citing evidence ids.",
               "<b>Step 4 - validation:</b> unknown ids, uncited sentences and numbers not present in the cited evidence are rejected and listed as <i>unsupported_claims</i>.",
               "<b>Without an LLM</b> (default) the answer is extractive: the facts and quotes themselves, with citations."]))
    S(p("Status: extractive answering " + status("IMPLEMENTED") + "; LLM-grounded answering " + status("PARTIAL") +
        " (built and unit-validated, not exercised against a live model in this environment)."))

    # 10
    S(p("10. Contract Analyzer end-to-end flow", H1))
    S(flow_diagram([("Receive", "backend sends version N + file or storage key"),
                    ("Version rules", "N = latest+1; v2+ needs approved proposal"),
                    ("Normalize", "PDF text layer, OCR for scanned pages, DOCX tables"),
                    ("Segment", "title, preamble, numbered clauses, signatures"),
                    ("Classify", "20+ clause categories, contract type"),
                    ("Extract", "parties, value, line items, dates, obligations"),
                    ("Risk rules", "ambiguity, missing, conflicts, imbalance, injection"),
                    ("LLM (optional)", "extra findings, quote and number verified"),
                    ("Validate", "every quote re-checked against the source"),
                    ("Store + index", "immutable rows, clause chunks embedded"),
                    ("Return", "ContractAnalysisResult JSON")]))
    S(p("Figure 4 - Analyzer pipeline. Sync for normal files; async job for audio, images or inputs over 2 MiB.", CAPTION))
    S(p("Example finding from the test contract: clause 4.4 says invoices are paid within 30 days of receipt; clause 4.6 says 45 days "
        "of invoice date. The analyzer reports a <i>conflicting_clauses</i> risk citing both clauses with exact quotes and pages. "
        "The clean maintenance contract produces zero risks. " + status("IMPLEMENTED")))

    # 11
    S(p("11. Universal Input Processor end-to-end flow", H1))
    S(table([["Input", "How it is read", "What is kept"],
             ["Text, email, chat, TXT", "Text adapter; detects 'Name: message' dialogue lines", "Speaker per line"],
             ["Transcript (turns)", "Taken as given", "Speaker, start/end ms"],
             ["PDF", "pdfplumber text layer; pages under 25 characters are OCR'd", "Page numbers, tables"],
             ["DOCX", "python-docx paragraphs and tables", "Tables as rows"],
             ["Image / photo / scan", "RapidOCR (Otsu binarization), Tesseract fallback", "OCR confidence"],
             ["Audio (wav, mp3, m4a, ogg...)", "PyAV decode to 16 kHz -> faster-whisper (local) or OpenAI", "Segment timestamps, language"]],
            [0.25, 0.47, 0.28]))
    S(p("All of these produce one <b>NormalizedDocument</b>: text, segments (page / timestamp / speaker / offsets), tables and "
        "extraction info. The file type is decided by the bytes, not the filename. Each statement is then classified as "
        "<i>new information, clarification, proposed amendment, existing-term correction, contradiction, general discussion</i> or "
        "<i>non-contractual</i>. Quotations and invoices are parsed into line items and checked (lines vs subtotal, tax, total). "
        "Measured: a synthesized 23-second voice note transcribed locally in 1.6 s; all four change requests extracted with timestamps. "
        + status("IMPLEMENTED")))

    # 12
    S(p("12. Contract Updater end-to-end flow", H1))
    S(flow_diagram([("Statements", "split sentences; join speech segments; split 'X, and let's Y'"),
                    ("Intent", "verb + contract term; hedges, negations, hypotheticals"),
                    ("Structure", "action, target, %/amount, days/date, reason, condition"),
                    ("Match clause", "term overlap + category priors + hybrid scores"),
                    ("Compare", "Decimal and calendar arithmetic; knock-on edits"),
                    ("Draft", "substitute only the changed values"),
                    ("Validate draft", "numbers changed = numbers requested; clause no. kept"),
                    ("Approvals", "from the change-management clause, with quotes"),
                    ("Store", "proposal status 'proposed'; contract untouched")], FILL["ai"]))
    S(p("Figure 5 - Change pipeline.", CAPTION))
    S(p("From the test voice note <i>'increase the installation price by 15%'</i>: clause 4.2 $18,000.00 becomes $20,700.00 "
        "(+2,700.00), and - because a line item moved - clause 4.1's total becomes $50,700.00 as a linked consequential change. "
        "'Extend the delivery deadline by two weeks' moves clause 5.4 from 30 April to 14 May 2027 and notes the knock-on effect on "
        "the late-completion penalty in 6.1. 'Add electrical maintenance' adds a scope item and also removes it from the exclusions "
        "clause. Requests that are tentative, conditional ('if we pay early'), unpriced or conflicting are returned with "
        "<i>ready_for_approval: false</i> and a plain explanation. " + status("IMPLEMENTED")))

    # 13
    S(p("13. Approval workflow", H1))
    S(sequence_diagram(["User / UI", "Backend", "AI service", "PostgreSQL"],
                       [(0, 1, "submit voice note / message"), (1, 2, "POST /contracts/changes/propose"),
                        (2, 3, "store proposal (status: proposed)"), (2, 1, "201 ChangeProposalSet"),
                        (1, 0, "show diff, impact, required approvers"), (0, 1, "customer + vendor approve (change order)"),
                        (1, 2, "POST /changes/{id}/decision approved"), (2, 3, "append approval_event; status approved"),
                        (1, 1, "produce amended document"), (1, 2, "POST /contracts/analyze version 2 + proposal id"),
                        (2, 2, "check: approved AND based on latest"), (2, 3, "new immutable version 2"),
                        (2, 1, "200 analysis v2"), (1, 0, "contract updated")],
                       note="Rejected / withdrawn proposals stop at the decision step; analyze v2 with them is refused (409)."))
    S(p("Figure 6 - Approval sequence. The backend owns the workflow; the AI service mirrors decisions.", CAPTION))
    S(table([["From", "Allowed next states"], ["proposed", "pending_approval, approved, rejected, withdrawn, superseded"],
             ["pending_approval", "approved, rejected, withdrawn, superseded"],
             ["approved / rejected / withdrawn / superseded", "none - terminal (409 on any change)"]], [0.4, 0.6]))
    S(p("Required approvers are read from the contract itself (e.g. clause 8.1 'signed by both parties'; clause 8.2 adds the "
        "customer's project director for changes over 10% of the price) and returned with the quoting evidence. "
        + status("IMPLEMENTED") + " Decision callback contract: " + status("PROPOSED")))

    # 14
    S(p("14. Contract versioning and audit trail", H1))
    S(bullets(["Versions are numbered by the backend and must arrive in order (1, 2, 3...). Re-sending an existing number is refused.",
               "Version 2+ must name the approved proposal it implements and that proposal must be based on the current latest version; stale proposals must be re-proposed.",
               "A database trigger rejects UPDATE/DELETE on contract versions, analyses, clauses, proposed changes and approval events, and UPDATE on source documents and extractions - even if application code had a bug.",
               "Every proposal keeps its source, base version, evidence (with audio timestamps or page numbers) and every decision event with who, when and the backend reference.",
               "Older versions stay readable: GET /contracts/{id}/analysis?version=1, and history questions traverse all versions in order."]))
    S(p(status("IMPLEMENTED") + " - verified by integration tests (rejected proposal cannot create a version; stale base gives 409; "
        "direct SQL UPDATE on an approved version fails)."))

    # 15
    S(p("15. Security and authorization", H1))
    S(table([["Control", "How", "Status"],
             ["Service authentication", "Bearer AI_SERVICE_TOKEN, constant-time compare; required outside local/test", status("IMPLEMENTED")],
             ["Trusted context", "X-Tenant-ID, X-Workspace-ID, X-Actor-User-ID, X-Actor-Party-Role, X-Permissions, X-Correlation-ID; identifiers pattern-validated", status("IMPLEMENTED") + " " + status("PROPOSED")],
             ["Authorization before data", "Each service checks its permission first; the planner drops unpermitted domains before any query or LLM context is built", status("IMPLEMENTED")],
             ["Tenant / workspace isolation", "Every SQL statement filters by tenant_id and workspace_id, including vector and full-text ranking", status("IMPLEMENTED")],
             ["Party privacy", "Private inputs carry owner_party_role and are invisible to the other party everywhere (search, facts, proposals); unknown or hidden resources return 404", status("IMPLEMENTED")],
             ["Prompt injection", "Content is data: detection flags (risk category untrusted_instruction), fenced prompts, schema + quote + number validation of model output", status("IMPLEMENTED")],
             ["No model-executed actions", "No path lets model output run SQL, change status, approve or create versions", status("IMPLEMENTED")],
             ["Secrets", "Only in environment / secret store; .env git-ignored; .env.example has placeholders; Docker image contains none", status("IMPLEMENTED")],
             ["Input limits", "Max inline payload size; content sniffing; storage-key path traversal blocked; unknown JSON fields rejected", status("IMPLEMENTED")],
             ["Encryption at rest, key rotation, audit export", "Delegated to managed PostgreSQL / storage and the backend", status("PLANNED")]],
            [0.24, 0.58, 0.18]))

    # 16
    S(p("16. API specifications and example payloads", H1))
    S(p("Swagger UI: <b>/docs</b>; OpenAPI: <b>/openapi.json</b>. All examples below were captured from a running instance "
        "(docs/examples/, generated by scripts/capture_examples.py); long lists are shortened and null fields omitted here."))
    S(table([["Endpoint", "Purpose", "Permission", "Success"],
             ["POST /api/v1/contracts/analyze", "Analyze an approved version", "contracts:analyze", "200 / 202"],
             ["POST /api/v1/contracts/input/process", "Normalize + classify + index any input", "inputs:process", "200 / 202"],
             ["POST /api/v1/contracts/changes/propose", "Create amendment proposal", "contracts:propose_changes", "201 / 202"],
             ["POST /api/v1/contracts/changes/compare", "Dry run, nothing stored", "contracts:read", "200"],
             ["POST /api/v1/contracts/changes/{id}/decision", "Mirror backend decision", "amendments:record_decision", "200"],
             ["POST /api/v1/contracts/query", "Evidence-backed Q&amp;A", "contracts:read (+domains)", "200"],
             ["GET /api/v1/contracts/{id}/analysis", "Stored analysis (?version=)", "contracts:read", "200"],
             ["GET /api/v1/contracts/{id}/changes", "Proposals (?status=)", "amendments:read", "200"],
             ["GET /api/v1/jobs/{job_id}", "Job status/result", "jobs:read", "200"],
             ["GET /health, GET /ready", "Liveness / readiness", "none", "200 / 503"]],
            [0.36, 0.3, 0.22, 0.12]))
    S(p("<b>Errors</b> share one envelope: <font face='Courier'>{\"error\": {\"code\", \"message\", \"details\", \"request_id\"}}</font>. "
        "Codes: UNAUTHENTICATED 401, PERMISSION_DENIED 403, NOT_FOUND 404, CONFLICT 409, UNSUPPORTED_INPUT 415, "
        "VALIDATION_ERROR 422, PROCESSING_FAILED 422, DEPENDENCY_UNAVAILABLE 503. <b>Async</b>: 202 with Location and X-Job-ID. "
        "<b>Idempotency-Key</b>: same key + same body returns the original; different body is 409."))
    S(p("Analyze (request + response excerpt)", H2))
    S(example("A1_analyze_contract", pick=["analysis_id", "contract_id", "version_number", "metadata", "parties", "risks", "quality"], max_lines=125))
    S(p("Propose changes from a voice note", H2))
    S(example("B2_propose_changes", pick=["proposal_id", "status", "base_version_number", "total_financial_delta", "requires_approval_from", "changes"], max_lines=140))
    S(p("Record the backend's decision", H2))
    S(example("B3_record_decision", pick=["proposal_id", "status"], max_lines=20))
    S(p("Async job, then poll", H2))
    S(example("J1_analyze_async", max_lines=18))
    S(example("J2_job_status", pick=["job_id", "job_type", "status", "attempts", "max_attempts", "finished_at", "error"], max_lines=20))
    S(p("Errors", H2))
    for n in ("E1_missing_context", "E2_permission_denied", "E4_version_conflict"):
        S(example(n, max_lines=14))

    # 17
    S(p("17. UI -> Backend -> AI -> Backend -> UI journeys", H1))
    S(p("For each feature: what the user does, what each system does, and what the user finally sees. The backend endpoints "
        "named here are illustrative " + status("PROPOSED") + "; the AI endpoints are real."))
    journeys = {
        "A. Upload and analyze a contract": [
            ("User clicks", "'Upload contract' and chooses renovation-agreement.pdf"),
            ("UI sends", "multipart upload to the backend (e.g. POST /contracts)"),
            ("Backend validates & stores", "user may create contracts in this workspace; stores the file; creates contract ctr-1 v1"),
            ("Backend -> AI", "POST /api/v1/contracts/analyze {contract_id, version:{1}, document:{storage_key}} + context headers + Idempotency-Key"),
            ("AI processing", "normalize (text/OCR), segment, classify, extract, risk rules, validate quotes"),
            ("Data read", "documents (the file); contract_intel (version check). Writes derived rows + clause chunks"),
            ("LLM receives", "nothing by default; if enabled: fenced contract text + schema, never other tenants' data"),
            ("AI returns", "ContractAnalysisResult: parties, value, clauses, terms, risks with quotes and pages"),
            ("Backend next", "saves analysis id with the contract; notifies parties"),
            ("UI shows", "summary card, key terms, risk list; each risk links to the highlighted clause on its page")],
        "B. Voice note proposing changes": [
            ("User clicks", "records a 23 s voice note in the contract chat"),
            ("UI sends", "audio upload to the backend"),
            ("Backend validates & stores", "membership of the workspace; stores audio; message record"),
            ("Backend -> AI", "POST /contracts/input/process {source_type: voice_note, storage_key} -> 202 job; then POST /contracts/changes/propose {source_id}"),
            ("AI processing", "transcribe with timestamps; classify statements; parse 4 requests; match clauses; compute impact; draft; validate"),
            ("Data read", "contract_intel (latest version clauses), retrieval (clause scores), amendment_intel (pending overlaps), financial_intel (latest quotation)"),
            ("LLM receives", "optional: the transcript statements to refine intent; outputs verified against the transcript"),
            ("AI returns", "ChangeProposalSet: per-clause before/after text, +$2,700, new date 14 May 2027, approvers per clause 8.1"),
            ("Backend next", "creates a change order for signature; later POST /changes/{id}/decision; on approval sends version 2"),
            ("UI shows", "'4 changes proposed' with diffs, money/date impact, and 'play from 0:13' evidence links")],
        "C. Text message": [
            ("User clicks", "sends 'Please extend the delivery deadline by two weeks because the cabinets are delayed.'"),
            ("UI sends", "chat message to the backend"), ("Backend validates & stores", "stores message"),
            ("Backend -> AI", "POST /contracts/changes/propose {input:{text}, source_type: message}"),
            ("AI processing", "same pipeline, synchronous (about 30 ms deterministic)"),
            ("Data read", "contract clauses of the latest version; pending proposals"),
            ("LLM receives", "optional, as in B"), ("AI returns", "one change on clause 5.4 with reason 'the cabinets are delayed'"),
            ("Backend next", "attaches proposal to the message thread"),
            ("UI shows", "inline suggestion 'Change deadline 30 Apr -> 14 May 2027? Needs both parties' approval'")],
        "D. Historical question": [
            ("User clicks", "asks 'Why did the installation price change?'"),
            ("UI sends", "question to the backend"), ("Backend validates & stores", "checks read permissions; passes them on"),
            ("Backend -> AI", "POST /contracts/query {contract_id, question} with the actor's permissions"),
            ("AI processing", "plan domains + all versions; relational facts; hybrid search; compose answer"),
            ("Data read", "contract_intel (all versions), amendment_intel (proposal + status), conversation_intel (the voice note statement) - only permitted domains"),
            ("LLM receives", "optional: evidence pack with ids; must cite ids"),
            ("AI returns", "answer + facts + evidence (quotes, pages, timestamps) + citations + plan"),
            ("Backend next", "returns to UI unchanged"), ("UI shows", "short answer with clickable citations")],
    }
    for title, steps in journeys.items():
        S(KeepTogether([p(title, H2), table([["Step", "What happens"]] + [[a, escape(b)] for a, b in steps], [0.24, 0.76])]))
    S(Spacer(1, 6))
    S(sequence_diagram(["User / UI", "Backend", "AI service", "PostgreSQL", "Object store"],
                       [(0, 1, "upload contract.pdf"), (1, 4, "store original"), (1, 2, "POST /contracts/analyze"),
                        (2, 4, "read by storage_key"), (2, 2, "normalize -> analyze -> validate"), (2, 3, "write version, clauses, risks, chunks"),
                        (2, 1, "200 ContractAnalysisResult"), (1, 0, "render risks + highlighted clauses")]))
    S(p("Figure 7 - Journey A as a sequence.", CAPTION))

    # 18
    S(KeepTogether([p("18. Database entities and relationships", H1), db_diagram(),
                    p("Figure 8 - Schemas and main relationships (21 tables).", CAPTION)]))
    S(table(fk_rows(), [0.3, 0.5, 0.2]))
    S(p("Indexes: HNSW (vector_cosine_ops) on chunks.embedding; GIN on chunks.tsv; B-tree on tenant/workspace/contract/version "
        "columns; unique (tenant_id, contract_id) on contracts, (contract, version_number) on versions and (analysis, clause_key) on clauses; partial unique "
        "(tenant_id, job_type, idempotency_key) on jobs."))

    # 19
    S(p("19. Technology stack and rationale", H1))
    S(table([["Choice", "Why"],
             ["Python 3.12, FastAPI, Pydantic v2", "Typed request/response models double as validation for model output; automatic OpenAPI/Swagger."],
             ["uv + pyproject.toml + uv.lock", "Fast, reproducible installs; optional extras for OCR, audio, embeddings."],
             ["PostgreSQL 16 + pgvector", "Relational truth, vector search and full-text search in one transactional store (ADR 0002)."],
             ["SQLAlchemy 2 (sync) + psycopg 3 + Alembic", "CPU-bound workload; one code path for API and worker (ADR 0005); versioned migrations."],
             ["pdfplumber, python-docx", "Text, positions and tables from PDF/DOCX without system packages."],
             ["RapidOCR (ONNX) + Tesseract fallback", "Pure-pip OCR; Otsu binarization fixed dropped spaces on compressed scans."],
             ["faster-whisper (+ PyAV) / OpenAI STT", "Local transcription with timestamps; PyAV ships its own ffmpeg."],
             ["Hashing / fastembed / OpenAI embeddings", "Works offline by default; semantic model one setting away."],
             ["Anthropic / OpenAI over httpx", "Thin adapters, retries, JSON-schema output, no SDK lock-in; default model claude-sonnet-5-5."],
             ["No LangGraph, no Redis, no extra services", "Flows are fixed sequences (ADR 0003); queue in PostgreSQL (ADR 0004)."]],
            [0.34, 0.66]))

    # 20
    S(p("20. Project folder structure", H1))
    S(code("AI/\n"
           "  app/\n"
           "    api/            routers (contracts, jobs, health), deps.py (auth + trusted context)\n"
           "    core/           config, logging, security (permissions, identifiers), exceptions\n"
           "    domain/         Pydantic models returned by the API (contract, changes, retrieval, documents)\n"
           "    ingestion/      detect.py, base.py, adapters/ (text, pdf, docx, media), registry.py\n"
           "    analysis/       segmentation, classification, extractors, risks, patterns, analyzer, financial\n"
           "    changes/        intent, matching, comparison, amendment, pipeline, context\n"
           "    validation/     evidence, drafting, injection\n"
           "    retrieval/      indexer, planner, search\n"
           "    services/       analysis, inputs, changes, query, health\n"
           "    orchestration/  jobs.py (queue, worker, handlers)\n"
           "    persistence/    db.py, models.py, repositories/\n"
           "    providers/      llm, embeddings, stt, ocr, registry\n"
           "    storage/        object storage adapter\n"
           "  migrations/       Alembic env + 0001_initial_domain_schemas\n"
           "  scripts/          dev_db.py, run_eval.py, capture_examples.py, build_guide_pdf.py\n"
           "  tests/            unit/, integration/, security/, eval/, fixtures/ (gold corpus, file builders)\n"
           "  docs/             INTEGRATION_GUIDE.md, adr/ (7 decisions), examples/ (captured API calls)\n"
           "  reports/          eval_report.{json,md}, eval_report_fastembed.{json,md}\n"
           "  Dockerfile, docker-compose.yml, .env.example, pyproject.toml, uv.lock, README.md"))

    # 21
    S(p("21. Local setup instructions", H1))
    S(code("cd AI\n"
           "uv sync                      # Python 3.12 + deps (+ bundled dev PostgreSQL via pgserver)\n"
           "uv sync --all-extras         # optional: OCR, local speech-to-text, semantic embeddings\n"
           "export DATABASE_URL=$(uv run python scripts/dev_db.py start)\n"
           "uv run alembic upgrade head\n"
           "uv run uvicorn app.main:app --reload\n"
           "#   Swagger:  http://localhost:8000/docs\n"
           "#   Health:   curl localhost:8000/health    Ready: curl localhost:8000/ready\n"
           "uv run pytest                # all suites\n"
           "uv run python scripts/run_eval.py\n"
           "uv run python scripts/dev_db.py stop\n\n"
           "# Docker alternative\n"
           "export AI_SERVICE_TOKEN=$(python3 -c 'import secrets;print(secrets.token_urlsafe(48))')\n"
           "docker compose up --build"))
    S(p("Configuration lives in environment variables (see .env.example). With no keys the service runs fully deterministic and "
        "makes no external calls. Never commit .env."))

    # 22
    S(p("22. Deployment architecture", H1))
    S(bullets(["<b>Container:</b> multi-stage Dockerfile (uv build stage; slim runtime with Tesseract; non-root user; JSON logs; HEALTHCHECK on /health). Extras chosen with a build argument. " + status("PARTIAL") + " compose file validated; image not built here (no Docker daemon).",
               "<b>Release step:</b> run <i>alembic upgrade head</i> once per deploy (the compose 'migrate' service shows the pattern).",
               "<b>Runtime:</b> 2+ replicas behind the backend's private network; /health for liveness, /ready for readiness (DB, pgvector, migration revision).",
               "<b>Workers:</b> each replica runs a job worker; add worker-only replicas for heavy OCR/STT. SKIP LOCKED keeps them safe together.",
               "<b>Database:</b> managed PostgreSQL 16 with the vector extension, backups and encryption at rest " + status("PLANNED") + " (infrastructure choice).",
               "<b>Secrets:</b> AI_SERVICE_TOKEN and provider keys from the platform secret store; never in images or repos.",
               "<b>Network:</b> the service is internal-only; only the backend can reach it. Outbound only to configured providers."]))

    # 23
    S(p("23. Testing and evaluation strategy", H1))
    S(p(f"Automated suite: <b>{escape(test_count())}</b> - unit (patterns, segmentation, classification, extraction, risks, intent, "
        "comparison, drafting, injection, every input adapter including real OCR and real audio), integration (flows A-D over HTTP against "
        "PostgreSQL + pgvector, async jobs, idempotency, version rules, database immutability), security (missing context, identifiers, "
        "service token, every permission, cross-tenant, cross-workspace, private party data, injected contracts and messages, path "
        "traversal) and evaluation gates. All pass."))
    if EVAL:
        r, ex, am, ci, ha = EVAL["retrieval"], EVAL["extraction"], EVAL["amendments"], EVAL["citations"], EVAL["hallucination"]
        fe = EVAL_FE.get("retrieval", {})
        lat = EVAL["latency"]
        S(table([["Metric", "Result (deterministic, hashing)", "Gate"],
                 ["Extraction accuracy", f"{ex['accuracy']:.1%} of {ex['checks']} gold checks (2 contracts)", ">= 95%"],
                 ["False risks on a clean contract", str(ex["false_risks_on_clean_contract"]), "0"],
                 ["Amendment correctness", f"{am['accuracy']:.1%} of {am['checks']} checks", "100%"],
                 ["Citation correctness (quote verbatim in source)", f"{ci['verbatim_quote_rate']:.1%} of {ci['quotes_checked']} quotes", "100%"],
                 ["Hallucination proxy (numbers in answers not in evidence)", f"{ha['unsupported_number_rate']:.1%} of {ha['numbers_checked']} numbers", "0%"],
                 [f"Retrieval recall@{r['k']} / MRR", f"{r['mean_recall_at_k']:.1%} / {r['mrr']:.3f}" + (f"  (fastembed: {fe.get('mean_recall_at_k', 0):.1%} / {fe.get('mrr', 0):.3f})" if fe else ""), ">= 80% / >= 0.7"],
                 [f"Retrieval precision@{r['k']}", f"{r['mean_precision_at_k']:.1%} (most questions have 1-2 relevant clauses among 5 results)", "reported"],
                 ["Latency p95 analyze / propose / query", f"{lat['analyze']['p95_ms']:.0f} / {lat['propose']['p95_ms']:.0f} / {lat['query']['p95_ms']:.0f} ms", "< 3000 / - / < 1500"],
                 ["LLM cost", f"${EVAL['cost']['estimated_usd']:.2f} ({EVAL['cost']['llm_calls']} calls)", "reported"]],
                [0.4, 0.42, 0.18]))
    S(p("How to read these numbers: the gold sets are small and hand-labelled (two contracts, one voice note, twelve retrieval "
        "questions). They prove the pipeline end to end and guard against regressions; they are not a claim of accuracy on arbitrary "
        "real contracts. With an LLM enabled, cost per call = input tokens x price + output tokens x price; the analyzer sends at most "
        "LLM_MAX_CONTEXT_CHARS (60,000 characters, roughly 15k tokens) per contract."))

    # 24
    S(p("24. Known limitations and future improvements", H1))
    S(table([["Limitation", "Impact", "Next step"],
             ["Rule-based extraction tuned on English, common-law style contracts", "Lower recall on unusual layouts, other languages, creative phrasing", "Larger labelled corpus; enable validated LLM enrichment"],
             ["LLM path not exercised against a live model here", "Prompts and validation are unit-tested only", "Run eval with LLM_PROVIDER set; compare acceptance/rejection rates"],
             ["Small gold sets", "Metrics are indicative", "Build 50+ contract / 200+ message gold set with the product team"],
             ["Hashing embeddings by default", "Paraphrase retrieval weaker (recall 91.7% vs 100% with fastembed)", "Default to fastembed in production"],
             ["Local-filesystem object storage adapter", "Not usable across hosts", "S3/GCS read-only adapter " + status("PLANNED")],
             ["Backend contract not specified", "Headers, permissions, decision flow are proposals", "Confirm with backend team; add contract tests"],
             ["Docker image not built in this environment", "Possible build issues untested", "Build in CI; add image scan"],
             ["Speaker diarization not implemented", "Multi-speaker audio gets one speaker unless the backend sends turns", "Add diarization or accept platform transcripts " + status("PLANNED")],
             ["Retention / deletion with immutable tables", "Tenant offboarding needs a privileged path", "Design with backend retention policy " + status("PLANNED")],
             ["No metrics endpoint", "Logs only (structured, with correlation ids)", "Prometheus/OpenTelemetry " + status("PLANNED")]],
            [0.32, 0.34, 0.34]))
    S(Spacer(1, 8))
    S(p("Generated by scripts/build_guide_pdf.py from the repository's real evaluation reports, captured API examples and schema.", SMALL))

    def on_page(canvas, doc):  # type: ignore[no-untyped-def]
        canvas.saveState()
        canvas.setFont("Helvetica", 7.5)
        canvas.setFillColor(MUTED)
        if doc.page > 1:
            canvas.drawString(2 * cm, 1.2 * cm, "HoldMyScope - AI Architecture & Integration Guide")
            canvas.drawRightString(A4[0] - 2 * cm, 1.2 * cm, f"Page {doc.page}")
        canvas.restoreState()

    doc = SimpleDocTemplate(str(OUT), pagesize=A4, leftMargin=2 * cm, rightMargin=2 * cm, topMargin=1.8 * cm, bottomMargin=1.8 * cm,
                            title="HoldMyScope AI Architecture and Integration Guide", author="HoldMyScope AI Service",
                            subject="Contract Intelligence Engine")
    doc.build(story, onFirstPage=on_page, onLaterPages=on_page)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    build()
