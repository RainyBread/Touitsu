"""Pitch-accent data extraction from UniDic (aType = accent nucleus).

Thin extractor: returns pronunciation + accent nucleus per morpheme via
fugashi. Mora splitting / pitch-contour logic lives in web/lib/pitch.js
(pure, node-tested) so the frontend renders the contour. MeCab runs for a
single queried word (fast); graceful empty result if UniDic/fugashi absent.
"""
from __future__ import annotations

from functools import lru_cache
from pathlib import Path

from .ops import atomic
from .readings import ReadingEngine

_ROOT = Path(__file__).resolve().parents[3]
_DEFAULT_UNIDIC = _ROOT.parent / "unidic-cwj-202512"


@lru_cache(maxsize=8)
def _engine(unidic_dir: str, mecabrc_dir: str, backend: str = "auto") -> ReadingEngine:
    return ReadingEngine(unidic_dir, mecabrc_dir=mecabrc_dir, backend=backend)


@atomic
def accent_data(
    word: str,
    unidic_dir: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
) -> dict:
    """Return {word, morphemes:[{surface, pron, nucleus}]} for a word."""
    engine = _engine(
        str(unidic_dir or _DEFAULT_UNIDIC),
        str(mecabrc_dir or (_ROOT / "data")),
        backend,
    )
    try:
        engine._ensure_tagger()
    except (ValueError, ImportError, OSError, RuntimeError):
        return {"word": word, "morphemes": [], "available": False}
    morphemes = []
    for node in engine._tagger(word):
        f = node.feature
        pron = getattr(f, "pron", None) or (f[10] if len(f) > 10 else None)
        atype = getattr(f, "aType", None) or (f[13] if len(f) > 13 else None)
        if not pron or pron == "*":
            continue
        try:
            nucleus = int(atype)
        except (TypeError, ValueError):
            nucleus = None
        morphemes.append({"surface": node.surface, "pron": pron, "nucleus": nucleus})
    return {"word": word, "morphemes": morphemes, "available": True}