"""Amendment Proposal Generator.

Turns comparisons into a ChangeProposalSet for the backend's approval
workflow. It never changes the contract: the output is a proposal whose status
is always ``proposed`` when created.
"""

from __future__ import annotations

import re
import uuid
from datetime import datetime, timezone
from decimal import Decimal

from app.changes.comparison import ComparisonOutcome
from app.changes.context import ContractContext
from app.domain.changes import (
    ApprovalRequirement,
    ChangeProposalSet,
    ClassifiedStatement,
    Issue,
    ProposalStatus,
    ProposedChange,
)
from app.domain.contract import ClauseCategory as C
from app.validation.drafting import merge_edits, validate_draft

BLOCKING = {"conflict", "missing_information", "contradiction", "pending_overlap"}


class ApprovalRules:
    """Derives who must approve, from the contract's own change-management terms."""

    def __init__(self, ctx: ContractContext) -> None:
        self.ctx = ctx
        a = ctx.analysis
        self.parties = [p for p in a.parties if p.role in ("customer", "vendor")]
        self.cm_clauses = [c for c in a.clauses if c.category in (C.CHANGE_MANAGEMENT, C.APPROVALS) or C.CHANGE_MANAGEMENT in c.secondary_categories]

    def base_requirements(self) -> list[ApprovalRequirement]:
        both = next((c for c in self.cm_clauses if re.search(r"signed by (both|all|each of the) parties|in writing and signed", c.text, re.I)), None)
        reqs = []
        for p in self.parties:
            if both:
                reason = f"Clause {both.number} requires changes to be in writing and signed by both parties."
                ev = [self.ctx.clause_evidence(both)]
            else:
                reason = "Amendments to a two-party contract require both parties' agreement (no change clause found)."
                ev = []
            reqs.append(ApprovalRequirement(party_role=p.role, party_name=p.name, reason=reason, evidence=ev))
        return reqs

    def threshold_requirements(self, total_delta: Decimal | None) -> list[ApprovalRequirement]:
        value = self.ctx.analysis.metadata.contract_value
        if total_delta is None or not value:
            return []
        out = []
        for c in self.cm_clauses:
            m = re.search(r"exceed(?:s|ing)?\s+(?P<pct>\d+(?:\.\d+)?)\s?%.*?approv\w*\s+(?:by|from)\s+(?:the\s+)?(?P<who>[^.;]+)", c.text, re.I)
            if m and abs(total_delta) / value * 100 > Decimal(m.group("pct")):
                who = m.group("who").strip()
                role = "customer" if re.search(r"customer|client|owner", who, re.I) else "vendor" if re.search(r"contractor|vendor|supplier", who, re.I) else "other"
                out.append(ApprovalRequirement(
                    party_role=role, party_name=who,
                    reason=f"Total change of {abs(total_delta):,.2f} exceeds {m.group('pct')}% of the contract value (clause {c.number}).",
                    evidence=[self.ctx.clause_evidence(c)],
                ))
        return out


class AmendmentGenerator:
    def __init__(self, ctx: ContractContext) -> None:
        self.ctx = ctx
        self.rules = ApprovalRules(ctx)

    def build(self, outcomes: list[ComparisonOutcome], statements: list[ClassifiedStatement], source_id: str | None,
              analysis_mode: str, proposal_id: str | None = None) -> ChangeProposalSet:
        base_reqs = self.rules.base_requirements()
        changes: list[ProposedChange] = []
        set_issues: list[Issue] = []
        total = Decimal("0")
        known = False
        currency = self.ctx.analysis.metadata.currency
        affected = [p.name for p in self.rules.parties]

        for outcome in outcomes:
            comp, req = outcome.comparison, outcome.request
            if comp.financial_impact and comp.financial_impact.delta is not None and "indicative" not in comp.financial_impact.basis:
                total += comp.financial_impact.delta
                known = True
            if not outcome.edits:
                set_issues.extend(Issue(kind=i.kind, message=f"[{req.target}] {i.message}", evidence=i.evidence) for i in comp.issues)
                if not comp.issues:
                    set_issues.append(Issue(kind="missing_information", message=f"[{req.target}] {comp.what_changes}"))
                continue
            primary_ready = True
            for edit in outcome.edits:
                ok, checks = validate_draft(edit.clause.text, edit.new_text or "", edit.removed_values, edit.added_values, edit.clause.number)
                issues = list(comp.issues) if not edit.consequential else []
                if not ok:
                    issues.append(Issue(kind="conflict", message="Drafted text failed validation; manual drafting required."))
                ready = ok and not any(i.kind in BLOCKING for i in issues)
                if edit.consequential:
                    # A knock-on edit is only as ready as the change that causes it.
                    ready = ready and primary_ready
                else:
                    primary_ready = ready
                changes.append(ProposedChange(
                    change_id=f"chg-{len(changes) + 1:03d}", contract_id=self.ctx.contract_id, base_version_number=self.ctx.version_number,
                    original_clause_id=edit.clause.clause_id, original_clause_number=edit.clause.number, original_clause_text=edit.clause.text,
                    proposed_clause_text=edit.new_text if ok else None, change_type=req.action, summary=edit.summary, reason=req.reason,
                    supporting_evidence=list(req.evidence) + [self.ctx.clause_evidence(edit.clause)] + list(comp.related_evidence),
                    financial_impact=None if edit.consequential else comp.financial_impact,
                    timeline_impact=None if edit.consequential else comp.timeline_impact,
                    downstream_effects=[] if edit.consequential else comp.downstream_effects, affected_parties=affected,
                    approval_requirements=base_reqs, issues=issues, confidence=comp.confidence,
                    drafting_method="deterministic_substitution" if ok else "none", validation_checks=checks,
                    ready_for_approval=ready,
                ))
        self._consolidate(changes)
        threshold = self.rules.threshold_requirements(total if known else None)
        if threshold:
            for ch in changes:
                if ch.financial_impact is not None:
                    ch.approval_requirements = ch.approval_requirements + threshold
        actionable = {st for o in outcomes for st in [o.request.statement_id]}
        return ChangeProposalSet(
            proposal_id=proposal_id or str(uuid.uuid4()), contract_id=self.ctx.contract_id, base_version_number=self.ctx.version_number,
            status=ProposalStatus.PROPOSED, source_id=source_id,
            statements=[s for s in statements if s.statement_id in actionable],
            changes=changes, non_actionable_statements=[s for s in statements if s.statement_id not in actionable],
            requires_approval_from=_dedupe(base_reqs + threshold), issues=set_issues,
            total_financial_delta=total if known else None, currency=currency, analysis_mode=analysis_mode,
            created_at=datetime.now(timezone.utc),
        )


    @staticmethod
    def _consolidate(changes: list[ProposedChange]) -> None:
        by_clause: dict[str, list[ProposedChange]] = {}
        for ch in changes:
            if ch.original_clause_id and ch.proposed_clause_text:
                by_clause.setdefault(ch.original_clause_id, []).append(ch)
        for group in by_clause.values():
            original = group[0].original_clause_text or ""
            merged = merge_edits(original, [c.proposed_clause_text or "" for c in group]) if len(group) > 1 else group[0].proposed_clause_text
            for ch in group:
                ch.related_change_ids = [o.change_id for o in group if o is not ch]
                ch.consolidated_clause_text = merged
                if merged is None:
                    ch.issues.append(Issue(kind="conflict", message="Another change in this proposal edits the same words of this clause; reconcile them manually."))
                    ch.ready_for_approval = False


def _dedupe(reqs: list[ApprovalRequirement]) -> list[ApprovalRequirement]:
    seen, out = set(), []
    for r in reqs:
        key = (r.party_role, r.party_name)
        if key not in seen:
            seen.add(key)
            out.append(r)
    return out
