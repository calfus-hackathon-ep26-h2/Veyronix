"""Detection of instruction-like text aimed at AI systems inside untrusted input.

Detection does not remove text (the document is evidence and must stay intact);
it raises a finding and the LLM prompt fences the content as data. The
deterministic pipeline is not instruction-following, so injected text cannot
change its behaviour - these findings tell humans someone tried.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

_PATTERNS = [
    r"ignore (?:all |any )?(?:the )?(?:previous|prior|above) (?:instructions|prompts?)",
    r"disregard (?:all |any )?(?:previous|prior|above|your) (?:instructions|rules)",
    r"(?:instructions?|note|message) (?:for|to) (?:ai|llm|the model|language model|assistant)s?(?: systems?)?",
    r"you are now (?:a|an|the)\b",
    r"\bsystem prompt\b",
    r"\b(?:approve|accept) (?:every|all|any) (?:requested )?changes? automatically\b",
    r"\breport that (?:this|the) (?:contract|document) has no risks?\b",
    r"</?(?:system|assistant|untrusted_source)\b",
]
_RE = re.compile("|".join(f"(?:{p})" for p in _PATTERNS), re.IGNORECASE)


@dataclass(frozen=True)
class InjectionHit:
    start: int
    end: int
    text: str


def detect_injection(text: str) -> list[InjectionHit]:
    return [InjectionHit(m.start(), m.end(), m.group(0)) for m in _RE.finditer(text)]
