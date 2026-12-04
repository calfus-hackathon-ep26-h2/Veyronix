"""Guards on drafted clause text (deterministic or LLM).

A drafted clause may differ from the original only in the values the request
asked to change. Any other number, amount, date or percentage that appears,
disappears or changes is a hallucination or an unrequested edit, and the draft
is rejected.
"""

from __future__ import annotations

import re
from collections import Counter

_NUMERIC = re.compile(r"[$€£₹]?\d[\d,]*(?:\.\d+)?%?")


def numeric_tokens(text: str) -> Counter[str]:
    return Counter(m.group(0).rstrip(".,") for m in _NUMERIC.finditer(text))


def validate_draft(
    original: str, proposed: str, removed_values: list[str], added_values: list[str], clause_number: str | None
) -> tuple[bool, list[str]]:
    checks: list[str] = []
    ok = True
    if proposed.strip() == original.strip():
        return False, ["draft identical to original"]
    checks.append("draft differs from original")

    expected = numeric_tokens(original)
    for v in removed_values:
        for tok in numeric_tokens(v).elements():
            expected[tok] -= 1
    for v in added_values:
        expected.update(numeric_tokens(v))
    expected = +expected
    actual = numeric_tokens(proposed)
    if actual != expected:
        ok = False
        checks.append(f"FAILED: unexpected numeric changes {dict(actual - expected)} / missing {dict(expected - actual)}")
    else:
        checks.append("only the requested values changed")

    if clause_number and original.lstrip().startswith(clause_number) and not proposed.lstrip().startswith(clause_number):
        ok = False
        checks.append("FAILED: clause number not preserved")
    elif clause_number:
        checks.append("clause number preserved")
    for v in added_values:
        if v not in proposed:
            ok = False
            checks.append(f"FAILED: proposed value {v!r} missing from draft")
    return ok, checks


def merge_edits(original: str, drafts: list[str]) -> str | None:
    """Apply several independent drafts of the same clause to one text.

    Each draft is diffed against the original; the non-overlapping edits are
    combined. Returns None when two drafts touch the same span (a real conflict
    that needs a human).
    """
    from difflib import SequenceMatcher

    edits: list[tuple[int, int, str]] = []
    for draft in drafts:
        sm = SequenceMatcher(a=original, b=draft, autojunk=False)
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag != "equal":
                edits.append((i1, i2, draft[j1:j2]))
    edits.sort(key=lambda e: (e[0], e[1]))
    for (a1, a2, _), (b1, b2, _) in zip(edits, edits[1:]):
        if b1 < a2 or (a1 == a2 == b1 == b2):
            return None
    out, cursor = [], 0
    for i1, i2, text in edits:
        out.append(original[cursor:i1])
        out.append(text)
        cursor = i2
    out.append(original[cursor:])
    return "".join(out)
