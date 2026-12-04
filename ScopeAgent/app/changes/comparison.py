"""Contract Comparison Engine: a request vs. the latest approved version.

All arithmetic (amounts, percentages, date shifts) is deterministic Decimal /
date math. The output says what changes, what stays the same, the financial and
timeline impact, downstream effects and any conflicts - plus the concrete
clause edits that the amendment generator turns into proposed clause text.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from datetime import timedelta
from decimal import ROUND_HALF_UP, Decimal

from app.analysis.patterns import (
    find_dates,
    find_durations,
    find_money,
    find_percents,
    format_date_like,
    format_like,
)
from app.analysis.text_utils import comma_list, list_items
from app.changes.context import ContractContext
from app.changes.matching import ClauseMatcher, match_confidence
from app.domain.changes import (
    ChangeAction,
    ChangeComparison,
    ChangeRequest,
    ClauseMatch,
    FinancialImpact,
    Issue,
    TimelineImpact,
)
from app.domain.contract import Clause
from app.domain.contract import ClauseCategory as C
from app.providers.embeddings import tokenize

CENT = Decimal("0.01")


@dataclass
class ClauseEdit:
    clause: Clause
    new_text: str | None
    summary: str
    consequential: bool = False
    removed_values: list[str] = field(default_factory=list)
    added_values: list[str] = field(default_factory=list)


@dataclass
class ComparisonOutcome:
    request: ChangeRequest
    comparison: ChangeComparison
    edits: list[ClauseEdit]


def _overlap(a: str, b: str) -> float:
    ta, tb = set(tokenize(a)), set(tokenize(b))
    return len(ta & tb) / len(ta) if ta else 0.0


_GENERIC_PREFIXES = {"price", "cost", "fee", "fees", "amoun", "rate", "sum", "value", "payme", "work", "charg", "date",
                     "deadl", "the", "total"}


def _nearest(items, text: str, target: str):  # type: ignore[no-untyped-def]
    """Pick the value (amount or date) the target refers to.

    Each value is scored by how many *distinctive* target words appear in its
    own label - the text since the previous separator ("demolition $6,500";
    "Milestone 1 (demolition) shall be completed by ..."). Generic words such
    as "price" or "deadline" do not count. Ties go to the value nearest a
    target word.
    """
    if not items:
        return None
    lowered = text.lower()
    prefixes = [t[:5] for t in tokenize(target)]
    specific = [p for p in prefixes if p not in _GENERIC_PREFIXES] or prefixes
    anchors = [m.start() for p in specific for m in re.finditer(re.escape(p), lowered)]
    if not anchors:
        return items[0]

    def label(it) -> str:  # type: ignore[no-untyped-def]
        start = max(lowered.rfind(sep, 0, it.start) for sep in (";", ":", "\n", ". "))
        return lowered[start + 1 : it.start]

    def score(it) -> tuple[int, int]:  # type: ignore[no-untyped-def]
        hits = sum(1 for p in specific if p in label(it))
        return (-hits, min(abs(it.start - a) for a in anchors))

    return min(items, key=score)


class ComparisonEngine:
    def __init__(self, ctx: ContractContext) -> None:
        self.ctx = ctx
        self.matcher = ClauseMatcher(ctx.clauses)
        self.value_clause = next(
            (c for c in ctx.clauses if c.category is C.CONTRACT_VALUE and re.search(r"total|contract price is|annual fee|contract sum", c.text, re.I)),
            None,
        )

    # ---------------------------------------------------------------- entry
    def compare(self, req: ChangeRequest) -> ComparisonOutcome:
        retrieval = self.ctx.retrieval_scores.get(req.request_id)
        match = self.matcher.best(req, retrieval)
        handler = {
            "financial": self._amount, "timeline": self._deadline,
        }.get(req.action.domain)
        if req.action is ChangeAction.ADD_SCOPE:
            outcome = self._add_scope(req, match)
        elif req.action is ChangeAction.REMOVE_SCOPE:
            outcome = self._remove_scope(req, match)
        elif match is None:
            outcome = self._unmatched(req)
        elif handler:
            outcome = handler(req, match)
        else:
            outcome = self._modify(req, match)
        self._pending_overlap(outcome)
        return outcome

    # -------------------------------------------------------------- helpers
    def _base(self, req: ChangeRequest, match: ClauseMatch | None, **kw) -> ChangeComparison:  # type: ignore[no-untyped-def]
        clause = self.ctx.clause(match.clause_id) if match else None
        conf = min(req.confidence, match_confidence(match)) if match else min(req.confidence, 0.3)
        kw.setdefault("what_changes", "")
        return ChangeComparison(
            request_id=req.request_id, action=req.action, target=req.target, matched_clause=match,
            original_clause_text=clause.text if clause else None, existing_value=None, proposed_value=None,
            confidence=round(conf, 3), issues=[Issue(kind="missing_information", message=m) for m in req.missing_information], **kw,
        )

    def _unmatched(self, req: ChangeRequest) -> ComparisonOutcome:
        comp = self._base(req, None, what_changes=f"No clause in version {self.ctx.version_number} could be matched to '{req.target}'.")
        comp.issues.append(Issue(kind="missing_information", message=f"Identify which clause '{req.target}' refers to."))
        return ComparisonOutcome(req, comp, [])

    def _references(self, phrase: str, exclude: set[str]) -> list[str]:
        out = []
        for c in self.ctx.clauses:
            if c.clause_id in exclude or c.clause_id in ("cl-preamble", "cl-signatures"):
                continue
            if phrase.lower() in c.text.lower():
                out.append(f"Clause {c.number or c.clause_id} ({c.heading or c.category.value}) refers to the {phrase} and is affected indirectly.")
        return out

    def _quotation_support(self, target: str) -> list:  # type: ignore[no-untyped-def]
        return sorted(
            (q for q in self.ctx.quotation_lines if _overlap(target, q.description) >= 0.5),
            key=lambda q: -_overlap(target, q.description),
        )

    # ------------------------------------------------------------- amounts
    def _amount(self, req: ChangeRequest, match: ClauseMatch) -> ComparisonOutcome:
        clause = self.ctx.clause(match.clause_id)
        assert clause is not None
        monies = find_money(clause.text)
        existing = _nearest(monies, clause.text, req.target)
        comp = self._base(req, match)
        if existing is None:
            comp.what_changes = f"Clause {clause.number} has no amount to change."
            comp.issues.append(Issue(kind="missing_information", message="No existing amount found in the matched clause."))
            return ComparisonOutcome(req, comp, [])
        old = existing.amount
        if req.action is ChangeAction.SET_AMOUNT and req.amount:
            new = req.amount.amount
        elif req.percent is not None:
            factor = Decimal(1) + (req.percent / 100 if req.action is ChangeAction.INCREASE_AMOUNT else -req.percent / 100)
            new = old * factor
        elif req.amount is not None:
            new = old + req.amount.amount if req.action is ChangeAction.INCREASE_AMOUNT else old - req.amount.amount
        else:
            comp.what_changes = f"Change to {req.target} requested, but its size is unknown."
            return ComparisonOutcome(req, comp, [])
        new = new.quantize(CENT, rounding=ROUND_HALF_UP)
        if new < 0:
            comp.issues.append(Issue(kind="conflict", message="The change would make the amount negative."))
            return ComparisonOutcome(req, comp, [])
        old_fmt, new_fmt = existing.raw, format_like(existing.raw, new, existing.currency)
        comp.existing_value, comp.proposed_value = old_fmt, new_fmt
        delta = new - old
        if delta == 0:
            comp.what_changes = f"Clause {clause.number} already states {old_fmt}; no change is needed."
            comp.issues.append(Issue(kind="contradiction", message=f"The request implies a different value, but clause {clause.number} already says {old_fmt}.",
                                     evidence=[self.ctx.clause_evidence(clause, existing.start, existing.end)]))
            return ComparisonOutcome(req, comp, [])
        comp.what_changes = f"{req.target.capitalize()} changes from {old_fmt} to {new_fmt} ({'+' if delta > 0 else ''}{delta:,.2f} {existing.currency})."
        before = self.ctx.analysis.metadata.contract_value
        is_total = self.value_clause is not None and clause.clause_id == self.value_clause.clause_id and before == old
        after = new if is_total else (before + delta if before is not None else None)
        significant = bool(before and abs(delta) / before >= Decimal(str(self.ctx.significant_change_ratio)))
        comp.financial_impact = FinancialImpact(
            currency=existing.currency, existing_amount=old, proposed_amount=new, delta=delta,
            delta_percent=(delta / old * 100).quantize(CENT) if old else None, contract_value_before=before,
            contract_value_after=after, significant=significant, basis="deterministic arithmetic on the contract amount",
        )
        edits = [ClauseEdit(clause, clause.text[: existing.start] + new_fmt + clause.text[existing.end :],
                            comp.what_changes, removed_values=[old_fmt], added_values=[new_fmt])]
        # Keep the contract internally consistent: a component change moves the total.
        if not is_total and self.value_clause is not None and before is not None and after is not None:
            vmoney = next((m for m in find_money(self.value_clause.text) if m.amount == before), None)
            if vmoney:
                new_total = format_like(vmoney.raw, after, vmoney.currency)
                edits.append(ClauseEdit(
                    self.value_clause,
                    self.value_clause.text[: vmoney.start] + new_total + self.value_clause.text[vmoney.end :],
                    f"Consequential: total contract price changes from {vmoney.raw} to {new_total}.",
                    consequential=True, removed_values=[vmoney.raw], added_values=[new_total],
                ))
                comp.downstream_effects.append(f"Clause {self.value_clause.number} total contract price changes from {vmoney.raw} to {new_total}.")
        sched = next((c for c in self.ctx.clauses if c.category is C.PAYMENT_TERMS and find_percents(c.text) and "deposit" in c.text.lower()), None)
        if sched:
            comp.unchanged.append(f"Payment schedule percentages in clause {sched.number} are unchanged; instalment amounts follow the new total.")
        for q in self._quotation_support(req.target):
            comp.related_evidence.append(q.evidence)
            if q.amount is not None and q.amount != new:
                comp.issues.append(Issue(kind="warning", message=f"{q.document_label} prices '{q.description}' at {q.amount:,.2f}, not {new:,.2f}.", evidence=[q.evidence]))
        if significant:
            comp.issues.append(Issue(kind="warning", message=f"Change exceeds {self.ctx.significant_change_ratio:.0%} of the contract value."))
        return ComparisonOutcome(req, comp, edits)

    # ------------------------------------------------------------ deadlines
    def _deadline(self, req: ChangeRequest, match: ClauseMatch) -> ComparisonOutcome:
        clause = self.ctx.clause(match.clause_id)
        assert clause is not None
        existing = _nearest(find_dates(clause.text), clause.text, req.target)
        comp = self._base(req, match)
        if existing is None:
            comp.what_changes = f"Clause {clause.number} contains no date to change."
            comp.issues.append(Issue(kind="missing_information", message="No existing date found in the matched clause."))
            return ComparisonOutcome(req, comp, [])
        if req.new_date:
            new = req.new_date
        elif req.duration_days is not None:
            sign = -1 if req.action is ChangeAction.SHORTEN_DEADLINE else 1
            new = existing.value + timedelta(days=sign * req.duration_days)
        else:
            comp.what_changes = f"Change to {req.target} requested without a new date or duration."
            return ComparisonOutcome(req, comp, [])
        old_fmt, new_fmt = existing.raw, format_date_like(existing, new)
        comp.existing_value, comp.proposed_value = old_fmt, new_fmt
        delta = (new - existing.value).days
        comp.what_changes = f"{req.target.capitalize()} moves from {old_fmt} to {new_fmt} ({delta:+d} days)."
        completion = self.ctx.analysis.metadata.completion_date
        is_completion = completion == existing.value
        exceeds = bool(completion and not is_completion and new > completion)
        later = [d for d in self.ctx.analysis.deadlines if d.due_date and d.due_date > existing.value and d.clause_id != clause.clause_id]
        comp.timeline_impact = TimelineImpact(
            existing_date=existing.value, proposed_date=new, delta_days=delta, exceeds_completion_date=exceeds,
            affected_milestones=[d.description for d in later] if not is_completion else [],
        )
        if exceeds:
            comp.issues.append(Issue(kind="conflict", message=f"The new date is after the completion date {completion}; the completion date must move too.",
                                     evidence=[self.ctx.clause_evidence(clause)]))
        comp.downstream_effects += self._references(req.target, {clause.clause_id})
        comp.unchanged.append("All other milestone dates are unchanged." if not later or is_completion else "Later milestones keep their dates unless changed separately.")
        edits = [ClauseEdit(clause, clause.text[: existing.start] + new_fmt + clause.text[existing.end :], comp.what_changes,
                            removed_values=[old_fmt], added_values=[new_fmt])]
        return ComparisonOutcome(req, comp, edits)

    # --------------------------------------------------------------- scope
    def _scope_clause(self, req: ChangeRequest) -> Clause | None:
        scope = [c for c in self.ctx.clauses if c.category is C.SCOPE_OF_WORK and list_items(c.text)]
        scope = scope or [c for c in self.ctx.clauses if c.category is C.SCOPE_OF_WORK]
        return max(scope, key=lambda c: _overlap(req.target, c.text), default=None)

    def _add_scope(self, req: ChangeRequest, match: ClauseMatch | None) -> ComparisonOutcome:
        clause = self._scope_clause(req)
        if clause is None:
            return self._unmatched(req)
        smatch = ClauseMatch(clause_id=clause.clause_id, clause_number=clause.number, heading=clause.heading,
                             category=clause.category.value, score=max(match.score if match else 0, 4.0),
                             matched_terms=[], method="structural (scope list)")
        comp = self._base(req, smatch)
        items = list_items(clause.text)
        already = next((it for it in items if _overlap(req.target, it.text) >= 0.8), None)
        if already:
            comp.what_changes = f"'{req.target}' is already in scope (clause {clause.number})."
            comp.issues.append(Issue(kind="contradiction", message="Requested addition is already in the contracted scope.",
                                     evidence=[self.ctx.clause_evidence(clause, already.start, already.end)]))
            return ComparisonOutcome(req, comp, [])
        edits: list[ClauseEdit] = []
        if items:
            last = items[-1]
            markers = re.findall(r"\(([a-z])\)", clause.text)
            next_letter = chr(ord(markers[-1]) + 1) if markers else "a"
            tail = clause.text[last.end :]
            # "(d) flooring." -> "(d) flooring;\n(e) <new item>."
            if tail.startswith("."):
                new_text = clause.text[: last.end] + f";\n({next_letter}) {req.target}." + tail[1:]
            else:
                new_text = clause.text[: last.end] + f"\n({next_letter}) {req.target};" + tail
        else:
            new_text = clause.text.rstrip() + f" The Works also include {req.target}."
        comp.what_changes = f"'{req.target}' is added to the scope of work in clause {clause.number}."
        comp.existing_value, comp.proposed_value = None, req.target
        edits.append(ClauseEdit(clause, new_text, comp.what_changes))
        # Exclusion conflict: the item is currently excluded.
        for excl in self.ctx.analysis.key_terms.exclusions:
            if _overlap(req.target, excl.summary) >= 0.6 and excl.clause_id:
                eclause = self.ctx.clause(excl.clause_id)
                if not eclause:
                    continue
                comp.issues.append(Issue(kind="conflict", message=f"'{excl.summary}' is currently excluded by clause {eclause.number}; the exclusion must be removed.",
                                         evidence=excl.evidence))
                redrafted = self._remove_from_exclusion(eclause, excl.summary)
                if redrafted:
                    edits.append(ClauseEdit(eclause, redrafted, f"Consequential: '{excl.summary}' removed from the exclusions in clause {eclause.number}.", consequential=True))
                comp.downstream_effects.append(f"Clause {eclause.number} exclusions change.")
        # Price for the new scope.
        before = self.ctx.analysis.metadata.contract_value
        currency = self.ctx.analysis.metadata.currency
        if req.amount:
            comp.financial_impact = FinancialImpact(currency=req.amount.currency, delta=req.amount.amount, contract_value_before=before,
                                                    contract_value_after=(before + req.amount.amount) if before is not None else None,
                                                    basis="amount stated in the request")
        else:
            quotes = self._quotation_support(req.target)
            if quotes and quotes[0].amount is not None:
                q = quotes[0]
                comp.related_evidence.append(q.evidence)
                comp.financial_impact = FinancialImpact(currency=q.currency or currency, delta=q.amount, contract_value_before=before,
                                                        contract_value_after=(before + q.amount) if before is not None else None,
                                                        basis=f"indicative: {q.document_label} prices this at {q.amount:,.2f}; the price must still be agreed")
                comp.issues = [i for i in comp.issues if "No price" not in i.message]
                comp.issues.append(Issue(kind="missing_information", message=f"Agree the price for '{req.target}' ({q.document_label} quotes {q.amount:,.2f}).", evidence=[q.evidence]))
            else:
                comp.financial_impact = FinancialImpact(currency=currency, contract_value_before=before, basis="unknown: no price stated or quoted")
        comp.unchanged.append("Existing scope items are unchanged.")
        return ComparisonOutcome(req, comp, edits)

    @staticmethod
    def _remove_from_exclusion(clause: Clause, item: str) -> str | None:
        m = re.search(r"(?P<items>[A-Z][^.]*?)\s+(?P<verb>are|is)\s+(?P<rest>(?:excluded|not included)[^.]*\.)", clause.text)
        if not m:
            return None
        parts = [p.text for p in comma_list(m.group("items")) if p.text.lower() != item.lower()]
        if not parts:
            return clause.text[: m.start()] + "[Deleted]" + clause.text[m.end():]
        joined = parts[0] if len(parts) == 1 else ", ".join(parts[:-1]) + " and " + parts[-1]
        joined = joined[0].upper() + joined[1:]
        verb = "is" if len(parts) == 1 else "are"
        return clause.text[: m.start()] + f"{joined} {verb} {m.group('rest')}" + clause.text[m.end():]

    def _remove_scope(self, req: ChangeRequest, match: ClauseMatch | None) -> ComparisonOutcome:
        candidates = [c for c in self.ctx.clauses if c.category in (C.SCOPE_OF_WORK, C.DELIVERABLES)]
        best = None
        for c in candidates:
            for it in list_items(c.text):
                score = _overlap(req.target, it.text)
                if score >= 0.5 and (best is None or score > best[2]):
                    best = (c, it, score)
        if best is None:
            comp = self._base(req, match)
            comp.what_changes = f"'{req.target}' was not found as a scope item."
            comp.issues.append(Issue(kind="missing_information", message=f"'{req.target}' is not a listed scope item; specify what to remove."))
            return ComparisonOutcome(req, comp, [])
        clause, item, _ = best
        smatch = ClauseMatch(clause_id=clause.clause_id, clause_number=clause.number, heading=clause.heading, category=clause.category.value,
                             score=max(match.score if match else 0, 4.0), matched_terms=sorted(set(tokenize(req.target)) & set(tokenize(item.text))),
                             method="structural (scope item)")
        comp = self._base(req, smatch)
        comp.existing_value, comp.proposed_value = item.text, "[Deleted]"
        comp.what_changes = f"Scope item '{item.text}' is deleted from clause {clause.number}."
        new_text = clause.text[: item.start] + "[Deleted]" + clause.text[item.end :]
        comp.unchanged.append("Other scope items are unchanged; item lettering is preserved.")
        # Price attached to the removed work in the price breakdown.
        before = self.ctx.analysis.metadata.contract_value
        line = max((t for t in self.ctx.analysis.financial_terms if t.term_type == "line_item" and _overlap(req.target, t.description) >= 0.5),
                   key=lambda t: _overlap(req.target, t.description), default=None)
        if line and line.amount is not None:
            comp.financial_impact = FinancialImpact(currency=line.currency, existing_amount=line.amount, delta=-line.amount, contract_value_before=before,
                                                    contract_value_after=(before - line.amount) if before is not None else None,
                                                    basis=f"indicative: clause {line.evidence[0].clause_number} prices this work at {line.amount:,.2f}; the credit must be agreed")
            comp.related_evidence.extend(line.evidence)
            comp.downstream_effects.append(f"Clause {line.evidence[0].clause_number} price breakdown and the total contract price will need adjusting once the credit is agreed.")
        return ComparisonOutcome(req, comp, [ClauseEdit(clause, new_text, comp.what_changes, removed_values=[])])

    # -------------------------------------------------------------- generic
    def _modify(self, req: ChangeRequest, match: ClauseMatch) -> ComparisonOutcome:
        clause = self.ctx.clause(match.clause_id)
        assert clause is not None
        comp = self._base(req, match)
        new_text = req.new_text or ""
        replacement = None
        for finder in (find_durations, find_percents, find_money, find_dates):
            new_vals, old_vals = finder(new_text), finder(clause.text)
            if new_vals and old_vals:
                old = _nearest(old_vals, clause.text, req.target)
                replacement = (old, new_vals[0].raw)
                break
        if replacement is None:
            comp.what_changes = f"Change to {req.target} requested; the new wording must be drafted manually."
            comp.issues.append(Issue(kind="missing_information", message="Could not determine which wording to replace."))
            return ComparisonOutcome(req, comp, [])
        old, new_raw = replacement
        if old.raw == new_raw:
            comp.what_changes = f"Clause {clause.number} already states {old.raw}."
            comp.issues.append(Issue(kind="contradiction", message=f"The statement implies the contract says otherwise, but clause {clause.number} states {old.raw}.",
                                     evidence=[self.ctx.clause_evidence(clause, old.start, old.end)]))
            return ComparisonOutcome(req, comp, [])
        comp.existing_value, comp.proposed_value = old.raw, new_raw
        comp.what_changes = f"{req.target.capitalize()} changes from {old.raw} to {new_raw} in clause {clause.number}."
        return ComparisonOutcome(req, comp, [ClauseEdit(clause, clause.text[: old.start] + new_raw + clause.text[old.end :], comp.what_changes,
                                                        removed_values=[old.raw], added_values=[new_raw])])

    def _pending_overlap(self, outcome: ComparisonOutcome) -> None:
        for edit in outcome.edits:
            pid = self.ctx.pending_clause_ids.get(edit.clause.clause_id)
            if pid:
                outcome.comparison.issues.append(Issue(kind="pending_overlap",
                                                       message=f"Clause {edit.clause.number} is already changed by pending proposal {pid}; approving both may conflict."))
