"""Statement classification and change-request extraction.

Most messages are not change requests. Each statement is classified first;
only ``proposed_amendment`` (and ``existing_term_correction``) statements are
parsed into structured ChangeRequests. Rules handle the common phrasings
deterministically; an LLM (when configured) handles the long tail, and its
output is validated: quoted statements must exist in the input and every
number it reports must appear in the statement.
"""

from __future__ import annotations

import re
import uuid
from dataclasses import dataclass
from datetime import date
from decimal import Decimal

from pydantic import BaseModel, Field

from app.analysis.patterns import find_dates, find_durations, find_money, find_percents
from app.analysis.text_utils import Piece, sentences
from app.core.logging import get_logger
from app.domain.changes import ChangeAction, ChangeRequest, ClassifiedStatement, StatementType
from app.domain.common import DetectedBy, Money
from app.domain.documents import NormalizedDocument
from app.providers.llm import LLMProvider, wrap_untrusted
from app.providers.registry import get_llm
from app.validation.evidence import make_evidence

logger = get_logger(__name__)

_REQUEST_LEAD = (
    r"(?:please\s+|kindly\s+|let'?s\s+|let us\s+|we(?:'d| would)?\s+(?:like|want|need)\s+to\s+|i(?:'d| would)?\s+(?:like|want)\s+to\s+"
    r"|can you\s+|could you\s+|we propose to\s+|i propose to\s+|we should\s+|we need to\s+|you need to\s+|go ahead and\s+"
    r"|(?:maybe|perhaps)\s+(?:we|you)\s+(?:could|can|should)\s+|could we\s+|can we\s+|we could\s+|i think we should\s+)"
)
_HEDGE = re.compile(r"\b(maybe|perhaps|might|thinking about|considering|wondering if)\b|^(?:could|can|should) we\b", re.I)
_HYPOTHETICAL = re.compile(r"\b(what if|if we were to|hypothetically|in theory)\b", re.I)
_NEGATED = re.compile(r"\b(don'?t|do not|no need to|shouldn'?t|should not|won'?t|will not|not going to)\s+(?:\w+\s+){0,2}(increase|raise|extend|add|remove|reduce|change|delay)", re.I)
_QUESTION_LEAD = re.compile(r"^(does|do|is|are|was|were|what|when|where|which|who|how|why|will|has|have|just to confirm|to clarify|could you clarify|can you confirm)\b", re.I)
_CORRECTION = re.compile(r"\b(should (?:read|say|be)|is (?:incorrect|wrong)|typo|mistake in|misstated)\b", re.I)
_NEW_INFO = re.compile(r"\b(fyi|for your information|we found|we discovered|the inspection (?:showed|revealed)|it turns out|turns out|please note that|note that)\b", re.I)
_ASSERTED_AGREEMENT = re.compile(r"\b(as agreed|we agreed|the contract says|according to the contract|the agreed (?:price|date))\b", re.I)
_CONTRACT_TERMS = re.compile(
    r"\b(price|cost|payment|pay|invoice|deposit|fee|deadline|milestone|completion|schedule|scope|works?|clause|contract|"
    r"agreement|warranty|penalt\w*|installation|painting|electrical|flooring|demolition|delivery|termination|quotation|quote|amendment)\b",
    re.I,
)

_VERBS = {
    "increase": ChangeAction.INCREASE_AMOUNT, "raise": ChangeAction.INCREASE_AMOUNT, "bump up": ChangeAction.INCREASE_AMOUNT,
    "decrease": ChangeAction.DECREASE_AMOUNT, "reduce": ChangeAction.DECREASE_AMOUNT, "lower": ChangeAction.DECREASE_AMOUNT,
    "cut": ChangeAction.DECREASE_AMOUNT, "extend": ChangeAction.EXTEND_DEADLINE, "push back": ChangeAction.EXTEND_DEADLINE,
    "postpone": ChangeAction.EXTEND_DEADLINE, "delay": ChangeAction.EXTEND_DEADLINE, "shorten": ChangeAction.SHORTEN_DEADLINE,
    "bring forward": ChangeAction.SHORTEN_DEADLINE, "add": ChangeAction.ADD_SCOPE, "include": ChangeAction.ADD_SCOPE,
    "remove": ChangeAction.REMOVE_SCOPE, "drop": ChangeAction.REMOVE_SCOPE, "delete": ChangeAction.REMOVE_SCOPE,
    "take out": ChangeAction.REMOVE_SCOPE, "exclude": ChangeAction.REMOVE_SCOPE, "change": ChangeAction.MODIFY_TERM,
    "update": ChangeAction.MODIFY_TERM, "set": ChangeAction.MODIFY_TERM, "move": ChangeAction.SET_DEADLINE,
}
_VERB_ALT = "|".join(sorted(_VERBS, key=len, reverse=True))
_VERB_AT_START = re.compile(rf"^(?:(?:and|also|so|then|but|ok(?:ay)?|now)[, ]+)*(?:also\s+)?{_REQUEST_LEAD}?(?:also\s+)?(?P<verb>{_VERB_ALT})\b", re.I)
_COORDINATED = re.compile(
    rf"[,;]\s+(?=(?:and|also|then|plus)\s+(?:also\s+)?{_REQUEST_LEAD}?(?:also\s+)?(?:{_VERB_ALT})\b)", re.I)


def _split_coordinated(piece: Piece) -> list[Piece]:
    """Split "increase X by 15%, and let's remove Y" into two statements, offsets preserved."""
    cuts = [m.end() for m in _COORDINATED.finditer(piece.text)]
    if not cuts:
        return [piece]
    out: list[Piece] = []
    bounds = [0, *cuts, len(piece.text)]
    for a, b in zip(bounds, bounds[1:]):
        chunk = piece.text[a:b]
        stripped = chunk.rstrip(" ,;")
        if stripped.strip():
            out.append(Piece(stripped, piece.start + a, piece.start + a + len(stripped)))
    return out


_REDUCTIONS = {"discount", "reduction", "rebate", "credit"}
_ADJUSTMENT = re.compile(
    r"^(?:an?\s+)?(?P<val>\d+(?:\.\d+)?\s*%|[$€£₹]\s?[\d,]+(?:\.\d+)?)\s+"
    r"(?P<kind>discount|reduction|rebate|credit|surcharge|premium|uplift|markup|mark-up)\s+(?:on|for|to|off)\s+"
    r"(?:the\s+)?(?P<target>.+)$", re.I)
_TIMELINE_WORDS = re.compile(r"\b(deadline|completion|milestone|date|schedule|handover|delivery|start)\b", re.I)
_MONEY_WORDS = re.compile(r"\b(price|cost|fee|rate|amount|payment|deposit|budget|value|sum)\b", re.I)
_DETERMINERS = re.compile(r"^(?:the|our|your|their|this|that|any|all|some|additional|extra|existing|current)\s+", re.I)


@dataclass
class ParsedStatement:
    statement: ClassifiedStatement
    requests: list[ChangeRequest]


def _clean_target(raw: str) -> str:
    target = raw.strip(" ,.;:")
    prev = None
    while prev != target:
        prev = target
        target = _DETERMINERS.sub("", target)
    return target


class IntentExtractor:
    def __init__(self, llm: LLMProvider | None = None) -> None:
        self._llm = llm

    @property
    def llm(self) -> LLMProvider:
        return self._llm or get_llm()

    # --------------------------------------------------------------- public
    def extract(self, doc: NormalizedDocument, source_id: str, source_type: str, use_llm: bool = True) -> list[ParsedStatement]:
        pieces = self._statements(doc)
        parsed = [self._rule_parse(doc, p, source_id, source_type, idx) for idx, p in enumerate(pieces)]
        if use_llm and self.llm.available:
            parsed = self._llm_refine(doc, parsed, source_id, source_type)
        return parsed

    # ------------------------------------------------------------ splitting
    @staticmethod
    def _statements(doc: NormalizedDocument) -> list[Piece]:
        """Split into statements.

        Speech-to-text cuts segments on pauses, not sentences, so a segment that
        does not end a sentence is joined with the next one from the same
        speaker (timed segments only). Coordinated requests in one sentence ("..., and let's remove X")
        are then split so each becomes its own statement.
        """
        spans: list[tuple[int, int]] = []
        joined: set[int] = set()
        prev = None
        for seg in doc.segments:
            joinable = (
                prev is not None
                and seg.start_ms is not None and prev.start_ms is not None
                and seg.speaker == prev.speaker
                and not prev.text.rstrip().endswith((".", "!", "?", ":"))
                and doc.text[spans[-1][1]: seg.char_start].strip() == ""
            )
            if joinable:
                spans[-1] = (spans[-1][0], seg.char_end)
                joined.add(len(spans) - 1)
            else:
                spans.append((seg.char_start, seg.char_end))
            prev = seg
        out: list[Piece] = []
        for i, (start, end) in enumerate(spans):
            text = doc.text[start:end]
            if i in joined:  # same length, so offsets stay exact
                text = text.replace("\n", " ")
            for piece in sentences(text, start):
                out.extend(_split_coordinated(piece))
        return out

    # ----------------------------------------------------------- classifier
    def classify(self, text: str) -> tuple[StatementType, str, float]:
        t = text.strip()
        if _NEGATED.search(t):
            return StatementType.GENERAL_DISCUSSION, "Mentions a change but explicitly declines it.", 0.8
        verb = _VERB_AT_START.search(t)
        has_terms = bool(_CONTRACT_TERMS.search(t))
        if _HYPOTHETICAL.search(t):
            return StatementType.GENERAL_DISCUSSION, "Hypothetical; not a request.", 0.75
        if _CORRECTION.search(t) and has_terms:
            return StatementType.EXISTING_TERM_CORRECTION, "Says an existing term is wrong and states the correct value.", 0.8
        if verb and has_terms:
            hedged = bool(_HEDGE.search(t))
            return (StatementType.PROPOSED_AMENDMENT,
                    "Requests a change to a contractual term" + (" (tentatively)." if hedged else "."),
                    0.7 if hedged else 0.9)
        if t.endswith("?") or _QUESTION_LEAD.match(t):
            return (StatementType.CLARIFICATION if has_terms else StatementType.NON_CONTRACTUAL,
                    "Asks a question about the contract." if has_terms else "Question unrelated to the contract.", 0.85)
        if _NEW_INFO.search(t):
            return StatementType.NEW_INFORMATION, "Reports new facts that may affect the contract.", 0.7 if has_terms else 0.6
        if _ASSERTED_AGREEMENT.search(t) and has_terms:
            return StatementType.GENERAL_DISCUSSION, "Refers to an existing agreement; checked for contradiction during comparison.", 0.6
        if has_terms:
            return StatementType.GENERAL_DISCUSSION, "Discusses contract topics without requesting a change.", 0.7
        return StatementType.NON_CONTRACTUAL, "No contractual content.", 0.85

    # --------------------------------------------------------------- parser
    def _rule_parse(self, doc: NormalizedDocument, piece: Piece, source_id: str, source_type: str, idx: int) -> ParsedStatement:
        stype, rationale, conf = self.classify(piece.text)
        ev = make_evidence(doc, piece.start, piece.end, source_id=source_id, source_type=source_type)
        statement = ClassifiedStatement(
            statement_id=f"st-{idx + 1:03d}", text=piece.text, statement_type=stype, speaker=ev.speaker,
            rationale=rationale, evidence=[ev], confidence=conf,
        )
        requests: list[ChangeRequest] = []
        if stype in (StatementType.PROPOSED_AMENDMENT, StatementType.EXISTING_TERM_CORRECTION):
            req = self.parse_request(piece.text, statement, conf)
            if req:
                requests.append(req)
            else:
                statement.rationale += " The requested change could not be structured; review manually."
        return ParsedStatement(statement, requests)

    def parse_request(self, text: str, statement: ClassifiedStatement, base_conf: float) -> ChangeRequest | None:
        t = text.strip().rstrip(".!?")
        reason = None
        rm = re.search(r"\b(?:because|due to|since|owing to)\s+(?P<r>[^,.;]+)", t, re.I)
        if rm:
            reason = rm.group("r").strip()
            t_core = t[: rm.start()].rstrip(" ,")
        else:
            t_core = t
        condition = None
        cm = re.search(r"[,\s]+(?P<c>(?:if|provided(?: that)?|as long as|on condition that|subject to)\s+[^,.;]+)$", t_core, re.I)
        if cm:
            condition = cm.group("c").strip()
            t_core = t_core[: cm.start()].rstrip(" ,")
        vm = _VERB_AT_START.search(t_core)
        correction = statement.statement_type is StatementType.EXISTING_TERM_CORRECTION
        if not vm and not correction:
            return None
        verb = vm.group("verb").lower() if vm else "change"
        action = _VERBS[verb]
        rest = t_core[vm.end():].strip() if vm else t_core
        missing: list[str] = []
        kwargs: dict = {}
        target = rest
        if condition:
            missing.append(f"The request is conditional ({condition}); the condition must be agreed and drafted explicitly.")

        # "add a 5% discount on flooring" is a price change, not new scope.
        adj = _ADJUSTMENT.match(rest) if action is ChangeAction.ADD_SCOPE else None
        if adj:
            action = ChangeAction.DECREASE_AMOUNT if adj.group("kind").lower() in _REDUCTIONS else ChangeAction.INCREASE_AMOUNT
            rest = f"{adj.group('target')} by {adj.group('val')}"

        if correction:
            m = re.search(
                r"(?:(?:the\s+)?(?:contract|agreement|clause [\d.]+)\s+(?:says|states)\s+)?(?P<target>[\w\s'-]+?)\s+(?:is|are)\s+"
                r"(?P<old>[^,]+?),?\s+but\s+(?:it\s+|they\s+)?should (?:be|read|say)\s+(?P<new>.+)$", t_core, re.I)
            m = m or re.search(r"(?P<target>.+?)\s+(?:should (?:read|say|be))\s+(?P<new>.+)$", t_core, re.I)
            if not m:
                return None
            target = re.sub(r"^(?:the\s+)?(?:contract|clause [\d.]+)\s+(?:says|states)\s+", "", m.group("target"), flags=re.I)
            action, kwargs["new_text"] = ChangeAction.MODIFY_TERM, m.group("new").strip()
            new_pct, new_money = find_percents(m.group("new")), find_money(m.group("new"))
            if new_money:
                action, kwargs["amount"] = ChangeAction.SET_AMOUNT, Money(amount=new_money[0].amount, currency=new_money[0].currency)
            elif new_pct:
                kwargs["percent"] = new_pct[0].value
        elif action in (ChangeAction.INCREASE_AMOUNT, ChangeAction.DECREASE_AMOUNT):
            m = re.search(r"^(?P<target>.+?)\s+(?P<prep>by|to)\s+(?P<val>.+)$", rest, re.I)
            if m:
                target = m.group("target")
                pct, money = find_percents(m.group("val")), find_money(m.group("val"))
                if m.group("prep").lower() == "to" and money:
                    action, kwargs["amount"] = ChangeAction.SET_AMOUNT, Money(amount=money[0].amount, currency=money[0].currency)
                elif pct:
                    kwargs["percent"] = pct[0].value
                elif money:
                    kwargs["amount"] = Money(amount=money[0].amount, currency=money[0].currency)
                else:
                    missing.append("The size of the change (amount or percentage) is not stated.")
            else:
                missing.append("The size of the change (amount or percentage) is not stated.")
        elif action in (ChangeAction.EXTEND_DEADLINE, ChangeAction.SHORTEN_DEADLINE, ChangeAction.SET_DEADLINE):
            m = re.search(r"^(?P<target>.+?)\s+(?P<prep>by|to|until|till)\s+(?P<val>.+)$", rest, re.I)
            if m:
                target = m.group("target")
                durs, dates = find_durations(m.group("val")), find_dates(m.group("val"))
                if m.group("prep").lower() == "by" and durs:
                    kwargs["duration_days"] = durs[0].days
                elif dates:
                    action, kwargs["new_date"] = ChangeAction.SET_DEADLINE, dates[0].value
                elif durs:
                    kwargs["duration_days"] = durs[0].days
                else:
                    missing.append("The new date or the length of the extension is not stated.")
            else:
                missing.append("The new date or the length of the extension is not stated.")
            if verb == "move" and not _TIMELINE_WORDS.search(target):
                return None
        elif action is ChangeAction.ADD_SCOPE:
            m = re.search(r"^(?P<target>.+?)\s+(?:to|in|into)\s+(?:the\s+)?(?:existing\s+|current\s+)?(?:scope|contract|works|agreement|project)\b", rest, re.I)
            target = m.group("target") if m else re.split(r"\s+(?:for|at)\s+[$€£₹]", rest)[0]
            money = find_money(rest)
            if money:
                kwargs["amount"] = Money(amount=money[0].amount, currency=money[0].currency)
            else:
                missing.append("No price is stated for the added scope.")
        elif action is ChangeAction.REMOVE_SCOPE:
            m = re.search(r"^(?P<target>.+?)(?:\s+from\s+(?:the\s+)?(?:scope|contract|works|agreement)\b|,|$)", rest, re.I)
            target = m.group("target") if m else rest
            missing.append("The price reduction for the removed scope is not stated.")
        else:  # modify_term: "change X from A to B" / "change X to B"
            m = re.search(r"^(?P<target>.+?)\s+(?:from\s+(?P<old>.+?)\s+)?to\s+(?P<new>.+)$", rest, re.I)
            if not m:
                return None
            target, kwargs["new_text"] = m.group("target"), m.group("new").strip()
            if _TIMELINE_WORDS.search(target) and find_dates(m.group("new")):
                action, kwargs["new_date"] = ChangeAction.SET_DEADLINE, find_dates(m.group("new"))[0].value
            elif _MONEY_WORDS.search(target) and find_money(m.group("new")):
                mm = find_money(m.group("new"))[0]
                action, kwargs["amount"] = ChangeAction.SET_AMOUNT, Money(amount=mm.amount, currency=mm.currency)

        target = _clean_target(target)
        if not target:
            return None
        conf = base_conf - 0.15 * len(missing) if action not in (ChangeAction.ADD_SCOPE, ChangeAction.REMOVE_SCOPE) else base_conf
        return ChangeRequest(
            request_id=f"rq-{statement.statement_id[3:]}", statement_id=statement.statement_id, action=action, target=target,
            reason=reason if not condition else (f"{reason}; " if reason else "") + f"conditional: {condition}",
            requested_by=statement.speaker, evidence=statement.evidence, missing_information=missing,
            confidence=round(max(0.3, conf), 3), **kwargs,
        )

    # ------------------------------------------------------------------ LLM
    def _llm_refine(self, doc, parsed, source_id, source_type):  # type: ignore[no-untyped-def]
        """Ask the LLM about statements the rules could not structure.

        Accepted only if (a) the statement id exists, (b) every number in the
        LLM's request appears in that statement, (c) the schema validates.
        """
        candidates = [p for p in parsed if not p.requests and p.statement.statement_type in (
            StatementType.PROPOSED_AMENDMENT, StatementType.GENERAL_DISCUSSION, StatementType.NEW_INFORMATION)]
        if not candidates:
            return parsed
        listing = "\n".join(f"[{p.statement.statement_id}] {p.statement.text}" for p in candidates)
        try:
            result = self.llm.complete_json(
                system=_LLM_INTENT_SYSTEM, user=wrap_untrusted(source_id, listing, source_type),
                schema=_LLMIntentResult, purpose="intent_extraction",
            )
        except Exception as exc:
            logger.warning("LLM intent extraction failed; using rule output", extra={"error": str(exc)[:200]})
            return parsed
        by_id = {p.statement.statement_id: p for p in candidates}
        for item in result.statements:
            target = by_id.get(item.statement_id)
            if not target:
                continue
            text = target.statement.text
            numbers = [str(n) for n in (item.percent, item.amount, item.duration_days) if n is not None]
            if any(re.sub(r"\.0+$", "", n) not in text.replace(",", "") for n in numbers):
                continue  # model reported a number the speaker never said
            target.statement.statement_type = item.statement_type
            target.statement.detected_by = DetectedBy.LLM
            target.statement.rationale = item.rationale
            if item.statement_type is StatementType.PROPOSED_AMENDMENT and item.action and item.target:
                target.requests.append(ChangeRequest(
                    request_id=f"rq-{item.statement_id[3:]}", statement_id=item.statement_id, action=item.action,
                    target=_clean_target(item.target), percent=item.percent,
                    amount=Money(amount=item.amount, currency=item.currency or "USD") if item.amount is not None else None,
                    duration_days=item.duration_days, new_date=item.new_date, new_text=item.new_text, reason=item.reason,
                    requested_by=target.statement.speaker, evidence=target.statement.evidence,
                    confidence=0.65, detected_by=DetectedBy.LLM,
                ))
        return parsed


class _LLMStatement(BaseModel):
    statement_id: str
    statement_type: StatementType
    rationale: str = Field(max_length=300)
    action: ChangeAction | None = None
    target: str | None = Field(default=None, max_length=200)
    percent: Decimal | None = None
    amount: Decimal | None = None
    currency: str | None = None
    duration_days: int | None = None
    new_date: date | None = None
    new_text: str | None = Field(default=None, max_length=1000)
    reason: str | None = Field(default=None, max_length=300)


class _LLMIntentResult(BaseModel):
    statements: list[_LLMStatement]


_LLM_INTENT_SYSTEM = (
    "Classify each statement from a conversation between a customer and a vendor about their contract. "
    "Types: proposed_amendment (asks to change a contractual term), clarification, new_information, "
    "existing_term_correction, contradiction, general_discussion, non_contractual. Most statements are NOT "
    "amendments. For proposed_amendment, extract the action and target and only numbers the speaker actually said."
)


def new_request_id() -> str:
    return f"rq-{uuid.uuid4().hex[:8]}"
