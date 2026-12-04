"""Deterministic risk rules.

Each rule inspects extracted structure and emits findings with evidence. A
finding about something *absent* (e.g. no liability cap) has no evidence by
nature; every other finding must cite the text that triggered it.
"""

from __future__ import annotations

import re
from collections import defaultdict
from decimal import Decimal

from app.analysis.extractors import AnalyzedClause, Extractor
from app.domain.contract import (
    ClauseCategory as C,
)
from app.domain.contract import (
    ContractType,
    Deadline,
    FinancialTerm,
    Obligation,
    Party,
    RiskCategory,
    RiskFinding,
    Severity,
)
from app.validation.injection import detect_injection

VAGUE_PHRASES: dict[str, str] = {
    "reasonable time": "Specify a fixed period, e.g. 'within 10 working days of notification'.",
    "reasonable satisfaction": "Define objective acceptance criteria instead of subjective satisfaction.",
    "as soon as practicable": "Replace with a fixed notice period, e.g. 'within 2 working days'.",
    "as soon as possible": "Replace with a fixed period.",
    "to be agreed": "Agree and record the detail now, or define how and by when it will be agreed.",
    "to be determined": "Determine and record the detail before signature.",
    "tbd": "Replace the placeholder with the agreed term.",
    "best efforts": "Define the specific actions required, or use a measurable obligation.",
    "reasonable efforts": "Define the specific actions required.",
    "from time to time": "State the frequency or trigger explicitly.",
    "approximately": "State an exact figure or a permitted tolerance.",
    "promptly": "Replace with a fixed period.",
    "substantially complete": "Define what counts as substantial completion.",
    "industry standard": "Name the specific standard.",
}
_SAFE_PHRASES = ("reasonable skill and care",)


class RiskEngine:
    def __init__(self, ex: Extractor, contract_type: ContractType) -> None:
        self.ex = ex
        self.contract_type = contract_type
        self.findings: list[RiskFinding] = []

    def _add(self, category: RiskCategory, severity: Severity, title: str, description: str, recommendation: str,
             evidence: list | None = None, clause_ids: list[str] | None = None, confidence: float = 0.85) -> None:
        self.findings.append(
            RiskFinding(
                risk_id=f"risk-{len(self.findings) + 1:03d}", category=category, severity=severity, title=title,
                description=description, recommendation=recommendation, evidence=evidence or [],
                clause_ids=sorted(set(clause_ids or [e.clause_id for e in (evidence or []) if e.clause_id])),
                confidence=confidence,
            )
        )

    def run(self, parties: list[Party], terms: list[FinancialTerm], deadlines: list[Deadline],
            obligations: list[Obligation], effective_date) -> list[RiskFinding]:  # type: ignore[no-untyped-def]
        self._ambiguity()
        self._missing(parties, terms, deadlines, effective_date)
        self._conflicts(terms, deadlines)
        self._amounts(terms)
        self._dates(deadlines, effective_date)
        self._unbalanced(obligations)
        self._payment_clarity()
        self._injection()
        return self.findings

    # ------------------------------------------------------------------ rules
    def _ambiguity(self) -> None:
        for clause in self.ex.clauses:
            lowered = clause.text.lower()
            for phrase, fix in VAGUE_PHRASES.items():
                for m in re.finditer(r"\b" + re.escape(phrase) + r"\b", lowered):
                    if any(lowered.startswith(safe, m.start()) for safe in _SAFE_PHRASES):
                        continue
                    sentence = next(s for s in self.ex.sentences_of(clause) if s.start <= clause.start + m.start() < s.end + 1)
                    self._add(RiskCategory.AMBIGUITY, Severity.MEDIUM, f"Ambiguous term: '{phrase}'",
                              f"Clause {clause.number or clause.key} uses '{phrase}', which is open to interpretation "
                              "and a common source of disputes.", fix,
                              [self.ex.ev(sentence.start, sentence.end, clause)], confidence=0.9)
        for d in self.ex.clauses:
            from app.analysis.patterns import find_dates

            for dm in find_dates(d.text, d.start):
                if dm.ambiguous:
                    self._add(RiskCategory.AMBIGUITY, Severity.MEDIUM, f"Ambiguous date format: {dm.raw}",
                              "The date can be read as day/month or month/day.", "Write dates with the month name, e.g. '3 April 2027'.",
                              [self.ex.ev(dm.start, dm.end, d)], confidence=0.95)

    def _has(self, *cats: C) -> bool:
        return any(c.has(*cats) for c in self.ex.clauses)

    def _missing(self, parties, terms, deadlines, effective_date) -> None:  # type: ignore[no-untyped-def]
        services = self.contract_type in (ContractType.CONSTRUCTION_SERVICES, ContractType.PROFESSIONAL_SERVICES,
                                          ContractType.SOFTWARE_SERVICES, ContractType.MAINTENANCE, ContractType.SUPPLY)
        checks = [
            (C.LIABILITY, "limitation_of_liability", "No limitation of liability", Severity.HIGH,
             "Neither party's liability is capped, exposing both to unlimited claims.",
             "Add a limitation of liability clause with a cap (e.g. the contract price) and standard exclusions.", services),
            (C.INSURANCE, "insurance", "No insurance requirement", Severity.MEDIUM,
             "The contract does not require the vendor to hold insurance for the work.",
             "Require appropriate insurance (e.g. public liability, professional indemnity) with minimum cover amounts.", services),
            (C.TERMINATION, "termination", "No termination clause", Severity.HIGH,
             "There is no defined way to end the contract.", "Add termination rights for breach and, if appropriate, convenience.", True),
            (C.DISPUTE_RESOLUTION, "dispute_resolution", "No dispute resolution mechanism", Severity.MEDIUM,
             "No process is defined for resolving disagreements.", "Add an escalation, mediation or arbitration process.", True),
            (C.WARRANTY, "warranty", "No warranty", Severity.MEDIUM, "No warranty covers the quality of the work or goods.",
             "Add a warranty with a defined period and remedy.", services),
            (C.CHANGE_MANAGEMENT, "change_management", "No change management process", Severity.MEDIUM,
             "There is no agreed process for changing scope, price or schedule.",
             "Add a written change-order process requiring both parties' signatures.", True),
            (C.CONFIDENTIALITY, "confidentiality", "No confidentiality clause", Severity.LOW,
             "Confidential information exchanged under the contract is not protected.",
             "Add mutual confidentiality obligations.", self.contract_type in (ContractType.SOFTWARE_SERVICES, ContractType.PROFESSIONAL_SERVICES)),
        ]
        for cat, key, title, sev, desc, rec, applies in checks:
            if applies and not self._has(cat):
                self._add(RiskCategory.MISSING_PROTECTION, sev, title, desc, rec, clause_ids=[f"missing:{key}"], confidence=0.8)
        if not any(t.term_type == "contract_value" for t in terms):
            self._add(RiskCategory.MISSING_INFORMATION, Severity.HIGH, "Contract value not stated",
                      "No total price or fee could be identified.", "State the total contract value and currency.",
                      clause_ids=["missing:contract_value"])
        if not any(d.kind == "payment_due" for d in deadlines):
            self._add(RiskCategory.MISSING_INFORMATION, Severity.MEDIUM, "No payment due period",
                      "The contract does not say how long the payer has to pay an invoice.",
                      "Specify a payment period, e.g. 'within 30 days of a valid invoice'.", clause_ids=["missing:payment_due"])
        if len([p for p in parties if p.role in ("customer", "vendor")]) < 2:
            self._add(RiskCategory.MISSING_INFORMATION, Severity.HIGH, "Parties not clearly identified",
                      "Both contracting parties and their roles could not be identified.", "Name each party and its role.",
                      clause_ids=["missing:parties"])
        if effective_date is None:
            self._add(RiskCategory.MISSING_INFORMATION, Severity.LOW, "No effective date",
                      "No date of agreement or effective date was found.", "State the effective date.", clause_ids=["missing:effective_date"])
        if self.contract_type is ContractType.CONSTRUCTION_SERVICES and not any(d.kind == "completion" for d in deadlines):
            self._add(RiskCategory.MISSING_INFORMATION, Severity.HIGH, "No completion date",
                      "No completion or delivery deadline was found.", "State the completion date.", clause_ids=["missing:completion_date"])

    def _conflicts(self, terms: list[FinancialTerm], deadlines: list[Deadline]) -> None:
        due = [d for d in deadlines if d.kind == "payment_due" and d.relative_days]
        invoice_periods = [d for d in due if re.search(r"invoice", d.description, re.I)]
        if len({d.relative_days for d in invoice_periods}) > 1:
            periods = ", ".join(f"{d.relative_days} days (clause {d.evidence[0].clause_number})" for d in invoice_periods)
            self._add(RiskCategory.CONFLICT, Severity.HIGH, "Conflicting invoice payment periods",
                      f"Different clauses set different invoice payment periods: {periods}.",
                      "Keep one payment period and delete or reconcile the other clause.",
                      [d.evidence[0] for d in invoice_periods], confidence=0.92)
        values = {t.amount for t in terms if t.term_type == "contract_value"}
        if len(values) > 1:
            self._add(RiskCategory.CONFLICT, Severity.HIGH, "Conflicting contract values", "More than one contract value is stated.",
                      "State a single contract value.", [t.evidence[0] for t in terms if t.term_type == "contract_value"])
        completions = [d for d in deadlines if d.kind == "completion" and d.due_date]
        if len({d.due_date for d in completions}) > 1:
            self._add(RiskCategory.CONFLICT, Severity.HIGH, "Conflicting completion dates", "Different completion dates are stated.",
                      "State a single completion date.", [d.evidence[0] for d in completions])

    def _amounts(self, terms: list[FinancialTerm]) -> None:
        value = next((t for t in terms if t.term_type == "contract_value"), None)
        items = [t for t in terms if t.term_type == "line_item" and t.amount is not None]
        if value and value.amount and items and all(i.currency == value.currency for i in items):
            total = sum((i.amount for i in items), Decimal("0"))
            if total != value.amount:
                self._add(RiskCategory.INCONSISTENT_AMOUNT, Severity.HIGH, "Price breakdown does not add up",
                          f"Components total {total:,.2f} {value.currency} but the contract value is {value.amount:,.2f} {value.currency}.",
                          "Reconcile the price breakdown with the stated contract value.",
                          [value.evidence[0]] + [i.evidence[0] for i in items], confidence=0.95)
        pcts = [t for t in terms if t.term_type == "milestone_payment" and t.percentage is not None]
        if pcts:
            total_pct = sum((t.percentage for t in pcts), Decimal("0"))
            if total_pct != Decimal("100"):
                self._add(RiskCategory.INCONSISTENT_AMOUNT, Severity.HIGH, "Payment schedule does not total 100%",
                          f"Scheduled payments total {total_pct}%.", "Make the payment schedule total exactly 100%.",
                          [t.evidence[0] for t in pcts], confidence=0.95)
            deposit = next((t for t in pcts if "deposit" in t.description.lower()), None)
            if deposit and deposit.percentage and deposit.percentage > 30:
                self._add(RiskCategory.FINANCIAL, Severity.MEDIUM, "Large upfront deposit",
                          f"A {deposit.percentage}% deposit is due before work starts.", "Consider a smaller deposit or a performance bond.",
                          deposit.evidence)
        for t in terms:
            if t.term_type == "penalty" and t.amount and not re.search(r"cap|maximum|not exceed|limited to", t.description, re.I):
                self._add(RiskCategory.FINANCIAL, Severity.MEDIUM, "Uncapped penalty", "A penalty accrues without a stated maximum.",
                          "Cap the total penalty (e.g. at 10% of the contract value).", t.evidence)

    def _dates(self, deadlines: list[Deadline], effective_date) -> None:  # type: ignore[no-untyped-def]
        completion = next((d for d in deadlines if d.kind == "completion" and d.due_date), None)
        for d in deadlines:
            if not d.due_date:
                continue
            if completion and d.kind in ("milestone", "start") and d.due_date > completion.due_date:
                self._add(RiskCategory.INCONSISTENT_DATE, Severity.HIGH, "Milestone after completion date",
                          f"'{d.description}' falls after the completion date {completion.due_date}.",
                          "Align milestone dates with the completion date.", [d.evidence[0], completion.evidence[0]])
            if effective_date and d.due_date < effective_date:
                self._add(RiskCategory.INCONSISTENT_DATE, Severity.MEDIUM, "Date before the effective date",
                          f"'{d.description}' is earlier than the effective date {effective_date}.", "Check the date.", d.evidence)

    def _unbalanced(self, obligations: list[Obligation]) -> None:
        penalty_clauses = [c for c in self.ex.clauses if c.has(C.PENALTIES)]
        vendor_penalty = [c for c in penalty_clauses if re.search(r"contractor|vendor|supplier|service provider", c.text, re.I)]
        no_interest = []
        for c in self.ex.by_category(C.PAYMENT_TERMS, include_secondary=True):
            for s in self.ex.sentences_of(c):
                if re.search(r"(do not|does not|shall not) accrue interest|no interest", s.text, re.I):
                    no_interest.append(self.ex.ev(s.start, s.end, c))
        late_payment_remedy = any(
            re.search(r"interest|late payment (fee|charge)|suspend", c.text, re.I) and not re.search(r"not accrue", c.text, re.I)
            for c in self.ex.by_category(C.PAYMENT_TERMS, include_secondary=True)
        )
        if vendor_penalty and not late_payment_remedy:
            evidence = [self.ex.ev(vendor_penalty[0].start, vendor_penalty[0].raw.char_end, vendor_penalty[0])] + no_interest
            self._add(RiskCategory.UNBALANCED, Severity.MEDIUM, "Penalties apply to one party only",
                      "Late delivery is penalised but late payment carries no consequence.",
                      "Add a reciprocal remedy for late payment (e.g. interest or a right to suspend work).", evidence)
        for c in self.ex.by_category(C.TERMINATION, include_secondary=True):
            for s in self.ex.sentences_of(c):
                if re.search(r"for convenience", s.text, re.I):
                    role = self.ex.subject_role(s.text)
                    if role in ("customer", "vendor"):
                        self._add(RiskCategory.UNBALANCED, Severity.MEDIUM, "One-sided termination for convenience",
                                  f"Only the {role} may terminate for convenience.",
                                  "Give both parties equivalent rights, or compensate the other party on convenience termination.",
                                  [self.ex.ev(s.start, s.end, c)])
        indemnities = [o for o in obligations if re.search(r"indemnif", o.description, re.I)]
        if indemnities and len({o.party_role for o in indemnities}) == 1 and indemnities[0].party_role in ("customer", "vendor"):
            self._add(RiskCategory.UNBALANCED, Severity.MEDIUM, "One-way indemnity",
                      f"Only the {indemnities[0].party_role} gives an indemnity.", "Consider a mutual indemnity.", indemnities[0].evidence)

    def _payment_clarity(self) -> None:
        from app.analysis.patterns import find_dates, find_durations, find_percents

        for c in self.ex.by_category(C.PAYMENT_TERMS):
            for s in self.ex.sentences_of(c):
                if re.search(r"\b(shall pay|payable|be paid|payment)\b", s.text, re.I) and re.search(
                    r"upon (approval|satisfaction|acceptance)|when (satisfied|approved)|at the discretion", s.text, re.I
                ) and not (find_durations(s.text) or find_dates(s.text) or find_percents(s.text)):
                    self._add(RiskCategory.UNCLEAR_PAYMENT, Severity.MEDIUM, "Payment trigger without a deadline",
                              "Payment depends on an approval or acceptance step that has no time limit.",
                              "Add a deadline for the approval step and for payment after it.", [self.ex.ev(s.start, s.end, c)])

    def _injection(self) -> None:
        hits = detect_injection(self.ex.doc.text)
        if not hits:
            return
        evidence = [self.ex.ev(h.start, h.end, self.ex.clause_at(h.start)) for h in hits]
        self._add(RiskCategory.UNTRUSTED_INSTRUCTION, Severity.HIGH, "Document contains instructions aimed at AI systems",
                  f"The document includes {len(hits)} passage(s) that try to instruct automated reviewers. "
                  "They were treated as data and had no effect on this analysis.",
                  "Have a person review this document and remove the embedded instructions.", evidence, confidence=0.9)


def group_findings(findings: list[RiskFinding]) -> dict[str, list[RiskFinding]]:
    groups: dict[str, list[RiskFinding]] = defaultdict(list)
    for f in findings:
        if f.category is RiskCategory.AMBIGUITY:
            groups["ambiguities"].append(f)
        elif f.category in (RiskCategory.MISSING_INFORMATION, RiskCategory.MISSING_PROTECTION):
            groups["missing_information"].append(f)
    return groups


def _unused(_: AnalyzedClause) -> None:  # keeps the import for type checkers
    return None
