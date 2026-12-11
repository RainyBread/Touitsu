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
    """Return {word, morphemes:[...]} for a word.

    Each morpheme carries the surface, the lemma (dictionary form), kana /
    kanaBase (base-form reading), pron / pronBase, POS, and the UniDic accent
    type. ``kanaBase`` + ``accent`` let the UI show the restored word's kana
    reading and pitch without re-tokenizing an irregular lemma (為る etc.).
    Punctuation is kept as a bare token with ``punct=True`` (no kana/pron)
    so the expanded ribbon can show sentence punctuation.
    """
    engine = _engine(
        str(unidic_dir or _DEFAULT_UNIDIC),
        str(mecabrc_dir or (_ROOT / "data")),
        backend,
    )
    try:
        engine._ensure_tagger()
    except (ValueError, ImportError, OSError, RuntimeError):
        return {"word": word, "morphemes": [], "available": False}
    def clean(value):
        return None if value in (None, "", "*") else value

    morphemes = []
    for node in engine._tagger(word):
        f = node.feature
        pos1 = getattr(f, "pos1", None)
        pos2 = getattr(f, "pos2", None)
        # Punctuation has no kana/pron but is still useful in the expanded
        # ribbon (read the sentence with its commas/periods). Keep it as a
        # bare token; the frontend renders it non-clickable.
        punct = pos1 == "補助記号"
        pron = clean(getattr(f, "pron", None) or (f[10] if len(f) > 10 else None))
        kana = clean(getattr(f, "kana", None) or (f[20] if len(f) > 20 else None))
        kana_base = clean(getattr(f, "kanaBase", None))
        pron_base = clean(getattr(f, "pronBase", None))
        atype = getattr(f, "aType", None) or (f[24] if len(f) > 24 else None)
        if not pron and not kana and not punct:
            continue
        accent = None
        if atype not in (None, "", "*"):
            accent = str(atype).strip() or None
        try:
            nucleus = int(atype)
        except (TypeError, ValueError):
            nucleus = None
        morphemes.append({
            "surface": node.surface,
            "lemma": getattr(f, "lemma", None),
            "pos1": pos1,
            "pos2": pos2,
            "c_type": getattr(f, "cType", None),
            "c_form": getattr(f, "cForm", None),
            "pron": pron,
            "kana": kana,
            "pron_base": pron_base,
            "kana_base": kana_base,
            "nucleus": nucleus,
            "accent": accent,
            "punct": punct,
        })
    return {"word": word, "morphemes": morphemes, "available": True}
