"""Keyword-weighted clause and contract-type classification.

Transparent and deterministic: every classification can be explained by the
terms that matched. Headings weigh three times more than body text.
"""

from __future__ import annotations

import re

from app.domain.contract import ClauseCategory as C
from app.domain.contract import ContractType

CATEGORY_TERMS: dict[C, tuple[str, ...]] = {
    C.PARTIES: ("between", "made on", "entered into", "party", "parties"),
    C.DEFINITIONS: ("definitions", "means", "interpretation", "defined"),
    C.SCOPE_OF_WORK: ("scope of work", "scope", "works", "services", "shall perform", "shall provide", "installation", "maintenance and support"),
    C.DELIVERABLES: ("deliverable", "deliver", "completion certificate", "drawings", "documentation", "report"),
    C.EXCLUSIONS: ("exclusion", "excluded", "not included", "does not include", "out of scope"),
    C.RESPONSIBILITIES: ("responsible for", "shall provide site access", "obligations", "customer shall provide", "client shall"),
    C.CONTRACT_VALUE: ("contract price", "total contract", "contract sum", "annual fee", "fixed price", "comprises", "total price"),
    C.PAYMENT_TERMS: ("payment", "invoice", "payable", "pay", "deposit", "late payment", "interest", "fees and payment"),
    C.TIMELINE: ("timeline", "commence", "milestone", "completed by", "completion date", "delivery deadline", "schedule", "term"),
    C.PENALTIES: ("liquidated damages", "penalty", "penalties", "service credit", "late fee"),
    C.TERMINATION: ("terminate", "termination", "terminating"),
    C.RENEWAL: ("renew", "renewal", "non-renewal", "successive"),
    C.WARRANTY: ("warrant", "warranty", "defect", "workmanship", "skill and care"),
    C.LIABILITY: ("liability", "liable", "indemnify", "indemnity", "limitation of liability"),
    C.INSURANCE: ("insurance", "insured", "indemnity insurance"),
    C.CONFIDENTIALITY: ("confidential", "confidentiality", "non-disclosure"),
    C.DISPUTE_RESOLUTION: ("dispute", "arbitration", "mediation", "courts of", "negotiation"),
    C.GOVERNING_LAW: ("governing law", "governed by", "laws of", "jurisdiction"),
    C.CHANGE_MANAGEMENT: ("change order", "variation", "change to the scope", "amendment", "changes", "change request"),
    C.APPROVALS: ("approval", "approve", "consent", "signed by both", "authorised", "authorized"),
    C.GENERAL: ("general", "notice", "entire agreement", "severability", "force majeure"),
}

_HEADING_HINTS: dict[str, C] = {
    "definition": C.DEFINITIONS, "scope": C.SCOPE_OF_WORK, "service": C.SCOPE_OF_WORK,
    "exclusion": C.EXCLUSIONS, "price": C.PAYMENT_TERMS, "payment": C.PAYMENT_TERMS, "fee": C.PAYMENT_TERMS,
    "timeline": C.TIMELINE, "schedule": C.TIMELINE, "term": C.TIMELINE, "penalt": C.PENALTIES,
    "service level": C.PENALTIES, "warrant": C.WARRANTY, "change": C.CHANGE_MANAGEMENT,
    "termination": C.TERMINATION, "renewal": C.RENEWAL, "dispute": C.DISPUTE_RESOLUTION,
    "governing law": C.GOVERNING_LAW, "liabilit": C.LIABILITY, "insurance": C.INSURANCE,
    "confidential": C.CONFIDENTIALITY, "general": C.GENERAL, "preamble": C.PARTIES, "signature": C.PARTIES,
}


def _count(term: str, text: str) -> int:
    # Allow short inflections ("warrant" -> "warranty", "terminate" -> "terminated")
    # but not unrelated longer words ("term" must not match "termination").
    return len(re.findall(r"\b" + re.escape(term) + r"\w{0,3}\b", text))


def classify_clause(heading: str | None, text: str) -> tuple[C, list[C], float]:
    h = (heading or "").lower()
    body = text.lower()
    scores: dict[C, float] = {}
    for cat, terms in CATEGORY_TERMS.items():
        score = sum(_count(t, body) for t in terms) + 3 * sum(_count(t, h) for t in terms)
        if score:
            scores[cat] = float(score)
    for hint, cat in _HEADING_HINTS.items():
        if _count(hint, h):
            scores[cat] = scores.get(cat, 0.0) + 4.0

    # Specialisations the body makes unambiguous.
    if re.search(r"\b(total contract price|contract price is|annual fee is|contract sum is|comprises)\b", body):
        scores[C.CONTRACT_VALUE] = scores.get(C.CONTRACT_VALUE, 0.0) + 14.0
    if re.search(r"\bshall deliver\b|\bdeliverables? (?:are|include|shall)\b", body):
        scores[C.DELIVERABLES] = scores.get(C.DELIVERABLES, 0.0) + 14.0
    if re.search(r"\b(customer|client) shall (provide|give|make)\b", body) and "pay" not in body:
        scores[C.RESPONSIBILITIES] = scores.get(C.RESPONSIBILITIES, 0.0) + 14.0
    if re.search(r"\b(require|requires)\b.*\bapproval\b", body):
        scores[C.APPROVALS] = scores.get(C.APPROVALS, 0.0) + 2.0

    if not scores:
        return C.GENERAL, [], 0.3
    ranked = sorted(scores.items(), key=lambda kv: kv[1], reverse=True)
    best, best_score = ranked[0]
    total = sum(scores.values())
    confidence = round(min(0.97, 0.45 + 0.5 * best_score / total), 3)
    secondary = [c for c, s in ranked[1:4] if s >= 0.5 * best_score]
    return best, secondary, confidence


TYPE_TERMS: dict[ContractType, tuple[str, ...]] = {
    ContractType.CONSTRUCTION_SERVICES: ("renovation", "construction", "contractor", "works", "site", "building", "installation", "demolition"),
    ContractType.MAINTENANCE: ("maintenance", "support", "service level", "incident", "renew"),
    ContractType.SOFTWARE_SERVICES: ("software", "licence", "license", "saas", "application", "source code"),
    ContractType.PROFESSIONAL_SERVICES: ("consulting", "professional services", "statement of work", "consultant"),
    ContractType.SUPPLY: ("supply", "goods", "purchase order", "delivery of goods", "supplier"),
    ContractType.NDA: ("non-disclosure", "confidential information", "nda"),
    ContractType.LEASE: ("lease", "landlord", "tenant", "rent", "premises"),
}


def classify_contract_type(title: str | None, text: str) -> tuple[ContractType, float]:
    t = (title or "").lower()
    body = text.lower()
    scores = {
        ct: sum(_count(term, body) for term in terms) + 5 * sum(_count(term, t) for term in terms)
        for ct, terms in TYPE_TERMS.items()
    }
    best, score = max(scores.items(), key=lambda kv: kv[1])
    if score == 0:
        return ContractType.OTHER, 0.3
    total = sum(scores.values())
    return best, round(min(0.95, 0.4 + 0.55 * score / total), 3)
