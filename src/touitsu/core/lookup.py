from __future__ import annotations

import threading
from collections import OrderedDict
from pathlib import Path

from .japanese import deinflect, norm_key
from .mdxio import LazyMDict, ensure_key_index, open_index
from .ops import atomic

_READER_CACHE: OrderedDict[str, LazyMDict] = OrderedDict()
_READER_CACHE_SIZE = 40
_READER_LOCK = threading.Lock()


def get_reader(path: str | Path) -> LazyMDict:
    key = str(Path(path).resolve())
    with _READER_LOCK:
        if key in _READER_CACHE:
            _READER_CACHE.move_to_end(key)
            return _READER_CACHE[key]
        reader = LazyMDict(key)
        _READER_CACHE[key] = reader
        if len(_READER_CACHE) > _READER_CACHE_SIZE:
            _READER_CACHE.popitem(last=False)
        return reader


@atomic
def dictionary_info(mdx_path: str) -> dict:
    """Read title/description/entry count from an mdx/mdd header."""
    return get_reader(mdx_path).header_info()


@atomic
def lookup_exact(mdx_path: str, word: str, index_dir: str) -> list[dict]:
    """Look up a headword exactly (also matches kana/case-normalized keys
    and kanji headwords via the UniDic reading index, when built)."""
    from .readings import reading_matches

    db = ensure_key_index(mdx_path, index_dir)
    con = open_index(db)
    rows = con.execute(
        "SELECT DISTINCT key FROM keys WHERE key = ? OR key_norm = ? LIMIT 32",
        (word, norm_key(word)),
    ).fetchall()
    con.close()
    keys = [row["key"] for row in rows]
    for key in reading_matches(db, norm_key(word)):
        if key not in keys:
            keys.append(key)
    reader = get_reader(mdx_path)
    results = []
    for key in keys:
        for html in reader.get_html(key):
            html = _resolve_link(reader, html)
            results.append({"key": key, "html": html})
    return results


def _resolve_link(reader, html: str, depth: int = 0) -> str:
    """Follow MDict @@@LINK= redirect entries to their target content."""
    target = html.strip()
    if depth >= 5 or not target.startswith("@@@LINK="):
        return html
    ref = target[len("@@@LINK="):].strip()
    for cand in reader.get_html(ref):
        return _resolve_link(reader, cand, depth + 1)
    return html


@atomic
def exact_keys(mdx_path: str, word: str, index_dir: str, limit: int = 16) -> list[str]:
    """Headword keys matching a query exactly/after normalization (no HTML)."""
    db = ensure_key_index(mdx_path, index_dir)
    con = open_index(db)
    rows = con.execute(
        "SELECT DISTINCT key FROM keys WHERE key = ? OR key_norm = ? LIMIT ?",
        (word, norm_key(word), limit),
    ).fetchall()
    con.close()
    return [row["key"] for row in rows]


@atomic
def lookup_prefix(mdx_path: str, prefix: str, index_dir: str, limit: int = 50) -> list[str]:
    """List headwords starting with a prefix (normalized match included)."""
    db = ensure_key_index(mdx_path, index_dir)
    con = open_index(db)
    like = _escape_like(prefix) + "%"
    nlike = _escape_like(norm_key(prefix)) + "%"
    rows = con.execute(
        "SELECT DISTINCT key FROM keys WHERE key LIKE ? ESCAPE '\\' "
        "OR key_norm LIKE ? ESCAPE '\\' LIMIT ?",
        (like, nlike, limit),
    ).fetchall()
    con.close()
    return [r["key"] for r in rows]


@atomic
def get_resource(mdd_path: str, name: str) -> bytes | None:
    """Fetch one audio/image/css resource from an mdd by name."""
    return get_reader(mdd_path).get_resource(name)


def _escape_like(text: str) -> str:
    return text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


@atomic
def lookup_suffix(mdx_path: str, suffix: str, index_dir: str, limit: int = 50) -> list[str]:
    """List headwords ending with a suffix (normalized match included)."""
    db = ensure_key_index(mdx_path, index_dir)
    con = open_index(db)
    like = "%" + _escape_like(suffix)
    nlike = "%" + _escape_like(norm_key(suffix))
    rows = con.execute(
        "SELECT DISTINCT key FROM keys WHERE key LIKE ? ESCAPE '\\' "
        "OR key_norm LIKE ? ESCAPE '\\' LIMIT ?",
        (like, nlike, limit),
    ).fetchall()
    con.close()
    return [r["key"] for r in rows]


@atomic
def lookup_by_mode(
    mdx_path: str, word: str, index_dir: str, mode: str = "full", limit: int = 50
) -> list[dict]:
    """Unified headword lookup: full (smart exact), prefix, or suffix.

    'full' uses exact + normalized match (deinflection is applied by the
    caller). 'prefix'/'suffix' return entries whose headword starts/ends
    with the query, capped at `limit` keys.
    """
    if mode == "prefix":
        keys = lookup_prefix(mdx_path, word, index_dir, limit)
    elif mode == "suffix":
        keys = lookup_suffix(mdx_path, word, index_dir, limit)
    else:
        return lookup_exact(mdx_path, word, index_dir)
    reader = get_reader(mdx_path)
    results = []
    for key in keys:
        for html in reader.get_html(key):
            results.append({"key": key, "html": _resolve_link(reader, html)})
    return results


@atomic
def deinflect_word(word: str) -> list[dict]:
    """Generate dictionary-form candidates for an inflected word."""
    return deinflect(word)