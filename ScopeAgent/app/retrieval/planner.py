"""Retrieval planner: which data domains, which versions, which known
relationships a question needs - decided before any search runs, and
intersected with what the actor is permitted to see."""

from __future__ import annotations

import re

from app.core.security import Permission, RequestContext
from app.domain.retrieval import DataDomain, RetrievalPlan, TemporalScope
from app.providers.embeddings import tokenize

_DOMAIN_CUES: dict[DataDomain, str] = {
    DataDomain.CONVERSATION: r"voice ?note|call|meeting|discuss\w*|said|say|message|transcript|mention\w*|talk\w*|chat|told|asked",
    DataDomain.FINANCIAL: r"quot\w*|invoice\w*|bill\w*|line item|tax|charged|priced",
    DataDomain.AMENDMENT: r"amend\w*|change\w*|approv\w*|reflect\w*|propos\w*|pending|reject\w*|updat\w*|version",
}
_PERMISSION = {
    DataDomain.CONTRACT: Permission.CONTRACTS_READ,
    DataDomain.CONVERSATION: Permission.CONVERSATIONS_READ,
    DataDomain.FINANCIAL: Permission.FINANCIALS_READ,
    DataDomain.AMENDMENT: Permission.AMENDMENTS_READ,
}
_QUESTION_WORDS = {
    "doe", "does", "did", "was", "were", "is", "are", "what", "which", "when", "how", "why", "who", "has", "have", "latest",
    "approved", "contract", "voice", "note", "quotation", "quote", "invoice", "change", "reflect", "discuss", "include",
    "additional", "we", "us", "about", "the", "and", "that", "this", "agreement", "version", "original", "current",
}


class RetrievalPlanner:
    def plan(self, question: str, ctx: RequestContext) -> RetrievalPlan:
        q = question.lower()
        cued = [d for d, cue in _DOMAIN_CUES.items() if re.search(rf"\b({cue})\b", q)]
        if cued:
            wanted = [DataDomain.CONTRACT, *cued]
            denied = [d for d in wanted if not ctx.has(_PERMISSION[d])]
        else:
            # The question names no source: search every domain the actor may
            # read. Unpermitted domains are simply not searched (not "denied").
            wanted = [DataDomain.CONTRACT, *_DOMAIN_CUES]
            denied = [] if ctx.has(Permission.CONTRACTS_READ) else [DataDomain.CONTRACT]
        allowed = [d for d in wanted if ctx.has(_PERMISSION[d])]

        version = re.search(r"\b(?:version|v)\s?(\d{1,3})\b", q)
        if version:
            temporal, number = TemporalScope.SPECIFIC_VERSION, int(version.group(1))
        elif re.search(r"\b(original|initial|first|previous|earlier|history|historical|before|used to)\b", q):
            temporal, number = TemporalScope.ALL_VERSIONS, None
        else:
            temporal, number = TemporalScope.LATEST, None

        raw_terms = [t for t in tokenize(question) if t not in _QUESTION_WORDS and len(t) > 2]
        key_terms = list(dict.fromkeys(raw_terms))

        steps = ["resolve contract within tenant/workspace", {
            TemporalScope.LATEST: "resolve latest approved contract version",
            TemporalScope.ALL_VERSIONS: "load all approved versions in order",
            TemporalScope.SPECIFIC_VERSION: f"resolve approved version {number}",
        }[temporal]]
        if DataDomain.FINANCIAL in allowed:
            steps.append("load newest financial documents and their line items for the contract")
        if DataDomain.AMENDMENT in allowed:
            steps.append("load proposals for the contract with approval status and resulting versions")
        if DataDomain.CONVERSATION in allowed:
            steps.append("load classified statements linked to the contract")
        rationale = (
            f"Domains {[d.value for d in allowed]} selected "
            + ("from question cues" if cued else "(no source named: all readable domains)")
            + (f"; {[d.value for d in denied]} wanted but not permitted" if denied else "")
            + f"; temporal scope {temporal.value}."
        )
        return RetrievalPlan(question=question, domains=allowed, denied_domains=denied,
                             named_domains=[d for d in cued if d in allowed], temporal_scope=temporal,
                             version_number=number, key_terms=key_terms, relational_steps=steps, rationale=rationale)
