"""UniDic reading index: kanji headword -> kana reading.

Solves "kana query cannot hit a kanji headword". MeCab (fugashi + the
compiled UniDic CWJ dictionary) runs ONLY at explicit build time; query
time reads a SQLite ``readings`` table, so lookup stays fast and offline.

A global word->reading cache (data/readings_cache.db) is shared across
dictionaries so common headwords are tokenized once.
"""
from __future__ import annotations

import re
import sqlite3
from functools import lru_cache
from pathlib import Path

from .japanese import katakana_to_hiragana, norm_key
from .mdxio import LazyMDict, ensure_key_index, index_path_for
from .ops import atomic
from .tokenizer import get_tokenizer

_KANJI_RE = re.compile(
    r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u3005\u3006\u3007\U00020000-\U0002ffff]"
)
_ROOT = Path(__file__).resolve().parents[3]
_DEFAULT_UNIDIC = _ROOT.parent / "unidic-cwj-202512"


def has_kanji(text: str) -> bool:
    return bool(_KANJI_RE.search(text))


class ReadingEngine:
    """Lazy fugashi tagger over UniDic CWJ with a persistent reading cache."""

    def __init__(
        self,
        unidic_dir: str | Path | None = None,
        cache_db: str | Path | None = None,
        mecabrc_dir: str | Path | None = None,
        backend: str = "auto",
    ):
        self.unidic_dir = Path(unidic_dir) if unidic_dir else _DEFAULT_UNIDIC
        self.mecabrc_dir = Path(mecabrc_dir) if mecabrc_dir else (_ROOT / "data")
        self.cache_db = Path(cache_db) if cache_db else None
        self.backend = backend
        self._tagger = None
        self._mem: dict[str, str] = {}
        self._con = None
        if self.cache_db:
            self.cache_db.parent.mkdir(parents=True, exist_ok=True)
            self._con = sqlite3.connect(self.cache_db)
            self._con.execute(
                "CREATE TABLE IF NOT EXISTS readings_cache(word TEXT PRIMARY KEY, reading TEXT)"
            )

    def _ensure_tagger(self):
        if self._tagger is not None:
            return
        self._tagger = get_tokenizer(
            self.unidic_dir, self.mecabrc_dir, backend=self.backend
        )
        # ``_tagger`` remains the callable used by readings/pitch; the
        # backend/version live on the Tokenizer object.

    def _cached(self, word: str) -> str | None:
        if word in self._mem:
            return self._mem[word]
        if self._con:
            row = self._con.execute(
                "SELECT reading FROM readings_cache WHERE word=?", (word,)
            ).fetchone()
            if row:
                self._mem[word] = row[0]
                return row[0]
        return None

    def _store(self, word: str, reading: str) -> None:
        self._mem[word] = reading
        if self._con:
            self._con.execute(
                "INSERT OR REPLACE INTO readings_cache VALUES(?,?)", (word, reading)
            )

    def reading_for(self, word: str) -> str | None:
        """Kana reading for a kanji-bearing word; None for pure-kana input."""
        if not has_kanji(word):
            return None
        cached = self._cached(word)
        if cached is not None:
            return cached
        self._ensure_tagger()
        parts = []
        for node in self._tagger(word):
            f = node.feature
            pron = getattr(f, "pron", None) or (f[10] if len(f) > 10 else None)
            lform = getattr(f, "lForm", None) or (f[6] if len(f) > 6 else None)
            parts.append(pron or lform or node.surface)
        reading = katakana_to_hiragana("".join(parts))
        self._store(word, reading)
        return reading

    def close(self):
        if self._con:
            self._con.commit()
            self._con.close()
            self._con = None


@lru_cache(maxsize=8)
def _lemma_engine(
    unidic_dir: str, mecabrc_dir: str, backend: str = "auto"
) -> ReadingEngine:
    return ReadingEngine(unidic_dir, mecabrc_dir=mecabrc_dir, backend=backend)


def lemmas_for(
    word: str,
    unidic_dir: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
) -> list[str]:
    """Optional UniDic lemmas, one per morpheme, used as extra candidates.

    Concatenating every lemma produced strings such as
    ``食べるさせるられるないた``; returning each morpheme lemma separately
    lets lookup try the real dictionary form ``食べる``.
    """
    try:
        engine = _lemma_engine(
            str(unidic_dir or _DEFAULT_UNIDIC),
            str(mecabrc_dir or (_ROOT / "data")),
            backend,
        )
        engine._ensure_tagger()
        out: list[str] = []
        for node in engine._tagger(word):
            f = node.feature
            lemma = getattr(f, "lemma", None)
            if not lemma and len(f) > 7:
                lemma = f[7]
            lemma = str(lemma or "").strip()
            if lemma and lemma != "*" and lemma != word and lemma not in out:
                out.append(lemma)
        return out
    except (ValueError, ImportError, OSError, RuntimeError):
        return []


def lemma_for(
    word: str,
    unidic_dir: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
) -> str | None:
    """First UniDic lemma (backward-compatible convenience wrapper)."""
    lemmas = lemmas_for(
        word, unidic_dir=unidic_dir, mecabrc_dir=mecabrc_dir, backend=backend
    )
    return lemmas[0] if lemmas else None


def short_units(
    text: str,
    unidic_dir: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
) -> tuple[list[str], bool]:
    """UniDic short-unit surfaces for selection truncation.

    Returns ``(tokens, used_unidic)``. When fugashi/UniDic is unavailable we
    degrade to whitespace/punctuation splitting instead of failing the lookup.
    """
    text = (text or "").strip()
    if not text:
        return [], False
    try:
        engine = _lemma_engine(
            str(unidic_dir or _DEFAULT_UNIDIC),
            str(mecabrc_dir or (_ROOT / "data")),
            backend,
        )
        engine._ensure_tagger()
        tokens = [str(node.surface) for node in engine._tagger(text) if str(node.surface).strip()]
        if tokens:
            return tokens, True
    except (ValueError, ImportError, OSError, RuntimeError):
        pass
    # Character fallback still lets "猫が好き" degrade to 猫/猫が/…; without
    # UniDic we cannot know short units, but refusing to trim is worse.
    return list(text), False


def _has_readings_table(con: sqlite3.Connection) -> bool:
    return con.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'"
    ).fetchone() is not None


@atomic
def build_reading_index(
    mdx_path: str,
    index_dir: str,
    unidic_dir: str | None = None,
    cache_db: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
) -> dict:
    """Build the kanji->kana readings table for one dictionary (incremental)."""
    db_path = ensure_key_index(mdx_path, index_dir)
    engine = ReadingEngine(unidic_dir, cache_db, mecabrc_dir, backend=backend)
    con = sqlite3.connect(db_path)
    con.execute("CREATE TABLE IF NOT EXISTS readings(key TEXT PRIMARY KEY, reading_norm TEXT)")
    done = {r[0] for r in con.execute("SELECT key FROM readings")}
    keys = [r[0] for r in con.execute("SELECT DISTINCT key FROM keys")]
    added = 0
    batch = []
    for key in keys:
        if key in done or not has_kanji(key):
            continue
        reading = engine.reading_for(key)
        if not reading:
            continue
        batch.append((key, norm_key(reading)))
        added += 1
        if len(batch) >= 2000:
            con.executemany("INSERT OR REPLACE INTO readings VALUES(?,?)", batch)
            batch = []
    if batch:
        con.executemany("INSERT OR REPLACE INTO readings VALUES(?,?)", batch)
    con.execute("CREATE INDEX IF NOT EXISTS idx_readings_norm ON readings(reading_norm)")
    con.commit()
    total = con.execute("SELECT COUNT(*) FROM readings").fetchone()[0]
    con.close()
    engine.close()
    return {"mdx_path": mdx_path, "added": added, "total_readings": total}


def reading_matches(db_path: str | Path, query_norm: str) -> list[str]:
    """Keys whose reading matches a normalized kana query (empty if no table)."""
    con = sqlite3.connect(f"{Path(db_path).resolve().as_uri()}?mode=ro", uri=True)
    try:
        if not _has_readings_table(con):
            return []
        rows = con.execute(
            "SELECT key FROM readings WHERE reading_norm=?", (query_norm,)
        ).fetchall()
        return [r[0] for r in rows]
    finally:
        con.close()


def reading_prefix_matches(
    db_path: str | Path, query_norm: str, limit: int = 8
) -> list[str]:
    """Keys whose normalized reading starts with a kana query prefix."""
    con = sqlite3.connect(f"{Path(db_path).resolve().as_uri()}?mode=ro", uri=True)
    try:
        if not _has_readings_table(con):
            return []
        rows = con.execute(
            "SELECT key FROM readings "
            "WHERE reading_norm >= ? AND reading_norm < ? "
            "ORDER BY reading_norm, key LIMIT ?",
            (query_norm, query_norm + "\U0010FFFF", limit),
        ).fetchall()
        return [r[0] for r in rows]
    finally:
        con.close()