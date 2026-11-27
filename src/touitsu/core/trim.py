"""Selection-lookup fallback: progressively remove trailing UniDic tokens.

Pure helpers so the truncation policy is testable without MeCab. The caller
provides token surfaces; ``trim_candidates`` returns the original text first,
then each shorter prefix (last token removed), down to a non-empty string.
"""
from __future__ import annotations

import re

_PUNCT_ONLY = re.compile(r"^[\W_]+$", re.UNICODE)


def trim_candidates(text: str, tokens: list[str]) -> list[str]:
    """Return [text, text-minus-last-token, ...] without empties/dupes."""
    text = (text or "").strip()
    if not text:
        return []
    out = [text]
    remaining = [t for t in (tokens or []) if t]
    while remaining:
        remaining = remaining[:-1]
        cand = "".join(remaining).strip()
        if not cand or cand in out or _PUNCT_ONLY.match(cand):
            continue
        out.append(cand)
    return out


def is_usable_token(surface: str) -> bool:
    """Whitespace and pure punctuation tokens do not change a text prefix."""
    s = (surface or "").strip()
    return bool(s) and not _PUNCT_ONLY.match(s)
