"""Tiny, dependency-free text helpers."""

import re

_WORD = re.compile(r"\b\w+\b")


def tidy(text: str) -> str:
    """Collapse runs of whitespace and trim the ends."""
    return " ".join(text.split())


def stats(text: str) -> dict[str, int]:
    """Count characters, words and non-empty lines."""
    return {
        "characters": len(text),
        "words": len(_WORD.findall(text)),
        "lines": sum(1 for line in text.splitlines() if line.strip()),
    }
