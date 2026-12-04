"""Deterministic extraction of contractual facts from classified clauses."""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date
from decimal import Decimal

from app.analysis.patterns import find_dates, find_durations, find_money, find_percents
from app.analysis.segmentation import RawClause
from app.analysis.text_utils import Piece, comma_list, list_items, sentences, strip_number
from app.domain.common import Evidence
from app.domain.contract import (
    ClauseCategory as C,
)
from app.domain.contract import (
    Deadline,
    FinancialTerm,
    KeyTerms,
    Obligation,
    Party,
    TermFinding,
)
from app.domain.documents import NormalizedDocument
from app.validation.evidence import make_evidence

CUSTOMER_ROLES = {"customer", "client", "owner", "buyer", "purchaser", "employer", "licensee", "tenant"}
VENDOR_ROLES = {"contractor", "vendor", "supplier", "service provider", "consultant", "seller", "provider", "licensor", "landlord"}

_PARTIES = re.compile(
    r"between\s+(?P<a>[A-Z][^()]{1,120}?)\s*\((?:the\s+)?[\"']?(?P<ra>[A-Za-z ]{2,40})[\"']?\)\s*,?\s*and\s+"
    r"(?P<b>[A-Z][^()]{1,120}?)\s*\((?:the\s+)?[\"']?(?P<rb>[A-Za-z ]{2,40})[\"']?\)"
)
_OBLIGATION = re.compile(r"\b(shall|must|agrees? to|is responsible for|are responsible for|will be responsible for)\b", re.I)
_EXCLUSION_SUBJECT = re.compile(r"^(?P<items>.+?)\s+(?:are|is)\s+(?:excluded|not included)", re.I)


@dataclass
class AnalyzedClause:
    raw: RawClause
    category: C
    secondary: list[C]
    confidence: float
    text: str

    @property
    def key(self) -> str:
        return self.raw.key

    @property
    def number(self) -> str | None:
        return self.raw.number

    @property
    def start(self) -> int:
        return self.raw.char_start

    def has(self, *cats: C) -> bool:
        return self.category in cats or any(c in cats for c in self.secondary)


class Extractor:
    """Holds the document and source identity so evidence is built consistently."""

    def __init__(self, doc: NormalizedDocument, clauses: list[AnalyzedClause], source_id: str) -> None:
        self.doc = doc
        self.clauses = clauses
        self.source_id = source_id
        self.role_aliases: dict[str, str] = {}  # defined term (lower) -> customer|vendor

    # ------------------------------------------------------------------ util
    def ev(self, start: int, end: int, clause: AnalyzedClause | None = None) -> Evidence:
        return make_evidence(
            self.doc, start, end, source_id=self.source_id, source_type="contract",
            clause_id=clause.key if clause else None, clause_number=clause.number if clause else None,
        )

    def sentences_of(self, clause: AnalyzedClause) -> list[Piece]:
        return [strip_number(p) for p in sentences(clause.text, clause.start)]

    def by_category(self, *cats: C, include_secondary: bool = False) -> list[AnalyzedClause]:
        if include_secondary:
            return [c for c in self.clauses if c.has(*cats)]
        return [c for c in self.clauses if c.category in cats]

    def clause_at(self, offset: int) -> AnalyzedClause | None:
        for c in self.clauses:
            if c.raw.char_start <= offset <= c.raw.char_end:
                return c
        return None

    # --------------------------------------------------------------- parties
    def parties(self) -> list[Party]:
        out: list[Party] = []
        m = _PARTIES.search(self.doc.text)
        if m:
            for name_g, role_g in (("a", "ra"), ("b", "rb")):
                name = m.group(name_g).strip().rstrip(",")
                defined = m.group(role_g).strip()
                role = self._role_for(defined)
                self.role_aliases[defined.lower()] = role
                out.append(
                    Party(
                        name=name, role=role, defined_as=defined,
                        evidence=[self.ev(m.start(name_g), m.end(role_g) + 1, self.clause_at(m.start()))],
                        confidence=0.95 if role != "other" else 0.6,
                    )
                )
            return out
        # Fallback: "Customer: Name" lines.
        for seg in self.doc.segments[:40]:
            lm = re.match(r"^(?P<role>[A-Za-z ]{3,30}):\s*(?P<name>[A-Z].{2,120})$", seg.text)
            if lm and self._role_for(lm.group("role")) != "other":
                role = self._role_for(lm.group("role"))
                self.role_aliases[lm.group("role").strip().lower()] = role
                out.append(Party(name=lm.group("name").strip(), role=role, defined_as=lm.group("role").strip(),
                                 evidence=[self.ev(seg.char_start, seg.char_end)], confidence=0.7))
        return out

    @staticmethod
    def _role_for(label: str) -> str:
        label = label.strip().lower()
        if label in CUSTOMER_ROLES:
            return "customer"
        if label in VENDOR_ROLES:
            return "vendor"
        return "other"

    def subject_role(self, sentence: str) -> str:
        head = sentence[:80].lower()
        if re.match(r"^(either|each|both|neither) part(y|ies)", head):
            return "mutual"
        positions = []
        for alias, role in {**{r: "customer" for r in CUSTOMER_ROLES}, **{r: "vendor" for r in VENDOR_ROLES}, **self.role_aliases}.items():
            m = re.search(r"\b(the\s+)?" + re.escape(alias) + r"\b", head)
            if m:
                positions.append((m.start(), role))
        return min(positions)[1] if positions else "unspecified"

    # --------------------------------------------------------------- metadata
    def effective_date(self) -> tuple[date | None, Evidence | None]:
        for clause in self.clauses[:3]:
            for s in self.sentences_of(clause):
                if re.search(r"made on|entered into|effective|dated", s.text, re.I):
                    dates = find_dates(s.text, s.start)
                    if dates:
                        return dates[0].value, self.ev(dates[0].start, dates[0].end, clause)
        return None, None

    def governing_law(self) -> tuple[str | None, Evidence | None]:
        for clause in self.by_category(C.GOVERNING_LAW, C.DISPUTE_RESOLUTION, include_secondary=True):
            m = re.search(r"(?:laws? of|governed by)\s+(?:the\s+)?(?P<law>[A-Z][\w ]+?(?: law)?)(?:[.,;]|$)", clause.text)
            if m:
                return m.group("law").strip(), self.ev(clause.start + m.start("law"), clause.start + m.end("law"), clause)
        return None, None

    # -------------------------------------------------------------- financial
    def financial_terms(self) -> list[FinancialTerm]:
        terms: list[FinancialTerm] = []
        value_found = False
        for clause in self.clauses:
            for s in self.sentences_of(clause):
                monies = find_money(s.text, s.start)
                lowered = s.text.lower()
                if not value_found and monies and re.search(r"total contract price|contract price is|contract sum|annual fee|total price|fixed price", lowered):
                    m = monies[0]
                    terms.append(FinancialTerm(term_type="contract_value", description=s.text, amount=m.amount, currency=m.currency,
                                               clause_id=clause.key, evidence=[self.ev(s.start, s.end, clause)], confidence=0.92))
                    value_found = True
                    continue
                # Price breakdowns span several ';'-separated pieces of one clause.
                is_breakdown = bool(re.search(r"comprises|consists of|broken down|breakdown", clause.text, re.I))
                if monies and (is_breakdown or (clause.category is C.CONTRACT_VALUE and len(monies) > 1)):
                    for m in monies:
                        label = self.doc.text[max(s.start, self._label_start(m.start, s.start)) : m.start].strip(" :;-")
                        terms.append(FinancialTerm(term_type="line_item", description=label or "component", amount=m.amount,
                                                   currency=m.currency, clause_id=clause.key,
                                                   evidence=[self.ev(self._label_start(m.start, s.start), m.end, clause)], confidence=0.88))
                    continue
                if clause.has(C.PENALTIES):
                    for m in monies:
                        terms.append(FinancialTerm(term_type="penalty", description=s.text, amount=m.amount, currency=m.currency,
                                                   clause_id=clause.key, evidence=[self.ev(s.start, s.end, clause)], confidence=0.85))
                    for p in find_percents(s.text, s.start):
                        if not monies:
                            terms.append(FinancialTerm(term_type="penalty", description=s.text, percentage=p.value,
                                                       clause_id=clause.key, evidence=[self.ev(s.start, s.end, clause)], confidence=0.75))
                    continue
                if clause.has(C.PAYMENT_TERMS) and re.search(r"deposit|upon|on completion|milestone|schedule", lowered):
                    for part in re.finditer(r"[^;:]+", s.text):
                        pcts = find_percents(part.group(0), s.start + part.start())
                        if pcts:
                            ps, pe = s.start + part.start(), s.start + part.end()
                            desc = self.doc.text[ps:pe].strip()
                            lead = len(self.doc.text[ps:pe]) - len(self.doc.text[ps:pe].lstrip())
                            terms.append(FinancialTerm(term_type="milestone_payment", description=desc.rstrip("."), percentage=pcts[0].value,
                                                       clause_id=clause.key, evidence=[self.ev(ps + lead, ps + lead + len(desc), clause)], confidence=0.85))
        return terms

    def _label_start(self, money_start: int, floor: int) -> int:
        cut = max(self.doc.text.rfind(";", floor, money_start), self.doc.text.rfind(":", floor, money_start), self.doc.text.rfind(",", floor, money_start - 1))
        start = floor if cut == -1 else cut + 1
        while start < money_start and self.doc.text[start] == " ":
            start += 1
        return start

    # --------------------------------------------------------------- deadlines
    def deadlines(self) -> list[Deadline]:
        out: list[Deadline] = []
        for clause in self.clauses:
            if clause.category in (C.DEFINITIONS, C.PARTIES):
                continue
            for s in self.sentences_of(clause):
                lowered = s.text.lower()
                for d in find_dates(s.text, s.start):
                    if clause.key == "cl-preamble":
                        continue
                    out.append(Deadline(description=s.text, kind=self._deadline_kind(lowered), due_date=d.value, clause_id=clause.key,
                                        evidence=[self.ev(s.start, s.end, clause)], confidence=0.6 if d.ambiguous else 0.92))
                for dur in find_durations(s.text, s.start):
                    kind = None
                    if clause.has(C.PAYMENT_TERMS) and re.search(r"pa(y|id)|invoice", lowered):
                        kind = "payment_due"
                    elif re.search(r"notice", lowered):
                        kind = "notice"
                    elif re.search(r"within|remed|respond", lowered):
                        kind = "other"
                    if kind:
                        out.append(Deadline(description=s.text, kind=kind, relative_days=dur.days, clause_id=clause.key,
                                            evidence=[self.ev(s.start, s.end, clause)], confidence=0.85))
        return out

    @staticmethod
    def _deadline_kind(text: str) -> str:
        if re.search(r"final completion|delivery deadline|completion date|completed in full|end date", text):
            return "completion"
        if "milestone" in text:
            return "milestone"
        if re.search(r"commence|start", text):
            return "start"
        return "other"

    # ------------------------------------------------------------- obligations
    def obligations(self) -> list[Obligation]:
        out: list[Obligation] = []
        for clause in self.clauses:
            if clause.category in (C.DEFINITIONS, C.PARTIES):
                continue
            for s in self.sentences_of(clause):
                if not _OBLIGATION.search(s.text):
                    continue
                role = self.subject_role(s.text)
                due = None
                d = find_dates(s.text) or []
                dur = find_durations(s.text) or []
                if d:
                    due = d[0].raw
                elif dur:
                    due = dur[0].raw
                out.append(Obligation(party_role=role, description=s.text, clause_id=clause.key, due=due,
                                      evidence=[self.ev(s.start, s.end, clause)], confidence=0.85 if role != "unspecified" else 0.6))
        return out

    # --------------------------------------------------------------- key terms
    def key_terms(self) -> KeyTerms:
        kt = KeyTerms()

        def whole(clause: AnalyzedClause) -> TermFinding:
            s = self.sentences_of(clause)
            first = s[0] if s else Piece(clause.text, clause.start, clause.start + len(clause.text))
            span_end = s[-1].end if s else first.end
            return TermFinding(summary=first.text[:300], clause_id=clause.key,
                               evidence=[self.ev(first.start, span_end, clause)], confidence=clause.confidence)

        for clause in self.clauses:
            cat = clause.category
            if cat is C.SCOPE_OF_WORK:
                items = list_items(clause.text, clause.start)
                if items:
                    for it in items:
                        kt.scope_of_work.append(TermFinding(summary=it.text, clause_id=clause.key,
                                                            evidence=[self.ev(it.start, it.end, clause)], confidence=0.9))
                else:
                    kt.scope_of_work.append(whole(clause))
            elif cat is C.EXCLUSIONS:
                added = False
                for s in self.sentences_of(clause):
                    m = _EXCLUSION_SUBJECT.match(s.text)
                    if m:
                        for it in comma_list(m.group("items"), s.start):
                            kt.exclusions.append(TermFinding(summary=it.text, clause_id=clause.key,
                                                             evidence=[self.ev(it.start, it.end, clause)], confidence=0.88))
                            added = True
                if not added:
                    kt.exclusions.append(whole(clause))
            else:
                target = {
                    C.DELIVERABLES: kt.deliverables, C.RESPONSIBILITIES: kt.responsibilities,
                    C.PAYMENT_TERMS: kt.payment_terms, C.CONTRACT_VALUE: kt.payment_terms, C.PENALTIES: kt.penalties,
                    C.TERMINATION: kt.termination, C.RENEWAL: kt.renewal, C.WARRANTY: kt.warranties,
                    C.DISPUTE_RESOLUTION: kt.dispute_resolution, C.CHANGE_MANAGEMENT: kt.change_management,
                    C.APPROVALS: kt.approval_requirements,
                }.get(cat)
                if target is not None:
                    target.append(whole(clause))
            if C.APPROVALS in clause.secondary or (cat is C.CHANGE_MANAGEMENT and re.search(r"approv|signed by", clause.text, re.I)):
                kt.approval_requirements.append(whole(clause))
        return kt


def contract_value(terms: list[FinancialTerm]) -> tuple[Decimal | None, str | None]:
    for t in terms:
        if t.term_type == "contract_value":
            return t.amount, t.currency
    return None, None
