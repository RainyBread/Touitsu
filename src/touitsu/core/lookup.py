from __future__ import annotations

import threading
from collections import OrderedDict
from pathlib import Path

from .japanese import deinflect, norm_key
from .mdxio import (
    LazyMDict,
    _index_has_reverse,
    ensure_key_index,
    ensure_reverse_index,
    open_index,
)
from .ops import atomic

_MAX_CODEPOINT = "\U0010FFFF"
_PREFIX_SQL = (
    "SELECT DISTINCT key FROM keys "
    "WHERE (key >= ? AND key < ?) "
    "   OR (key_norm >= ? AND key_norm < ?) "
    "ORDER BY key LIMIT ?"
)
_SUFFIX_REV_SQL = (
    "SELECT DISTINCT key FROM keys "
    "WHERE (key_rev >= ? AND key_rev < ?) "
    "   OR (key_norm_rev >= ? AND key_norm_rev < ?) "
    "ORDER BY key LIMIT ?"
)
_SUFFIX_LIKE_SQL = (
    "SELECT DISTINCT key FROM keys WHERE key LIKE ? ESCAPE '\\' "
    "OR key_norm LIKE ? ESCAPE '\\' LIMIT ?"
)

_READER_CACHE: OrderedDict[str, LazyMDict] = OrderedDict()
_READER_CACHE_FLOOR = 40
_READER_CACHE_SIZE = _READER_CACHE_FLOOR
_READER_LOCK = threading.Lock()


def ensure_reader_cache_capacity(dictionary_count: int, extra: int = 16) -> int:
    """Grow the reader LRU so a normal scan over all enabled dictionaries
    keeps every reader resident.

    The old fixed cache of 40 thrashed as soon as more than 40 dictionaries
    were enabled: each sequential lookup evicted readers needed again on the
    very next query, rebuilding LazyMDict (full key list) every time. Never
    shrinks the capacity, so temporarily filtering dictionaries cannot cause
    immediate re-opens either.
    """
    global _READER_CACHE_SIZE
    wanted = max(_READER_CACHE_FLOOR, int(dictionary_count) + max(0, int(extra)))
    with _READER_LOCK:
        if wanted > _READER_CACHE_SIZE:
            _READER_CACHE_SIZE = wanted
        return _READER_CACHE_SIZE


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
def exact_keys_many(
    mdx_path: str, words: list[str], index_dir: str, limit: int = 400
) -> list[str]:
    """Resolve many exact/normalized candidates in one indexed query."""
    clean = list(dict.fromkeys(w for w in words if w))
    if not clean:
        return []
    db = ensure_key_index(mdx_path, index_dir)
    con = open_index(db)
    ph = ",".join("?" * len(clean))
    norms = [norm_key(w) for w in clean]
    rows = con.execute(
        f"SELECT DISTINCT key FROM keys "
        f"WHERE key IN ({ph}) OR key_norm IN ({ph}) LIMIT ?",
        (*clean, *norms, max(1, limit)),
    ).fetchall()
    con.close()
    return [r["key"] for r in rows]


@atomic
def lookup_prefix(mdx_path: str, prefix: str, index_dir: str, limit: int = 50) -> list[str]:
    """List headwords starting with a prefix (normalized match included).

    Explicit range predicates (not LIKE) keep the B-tree usable: SQLite's
    default case-insensitive LIKE otherwise turns this into a full scan of
    every 1M-key dictionary.
    """
    db = ensure_key_index(mdx_path, index_dir)
    nprefix = norm_key(prefix)
    con = open_index(db)
    rows = con.execute(
        _PREFIX_SQL,
        (
            prefix,
            prefix + _MAX_CODEPOINT,
            nprefix,
            nprefix + _MAX_CODEPOINT,
            limit,
        ),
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
    """List headwords ending with a suffix (normalized match included).

    Uses reversed-key range indexes when schema v3 is ready; otherwise keeps
    the legacy LIKE scan and asks the background worker to upgrade the index.
    """
    db = ensure_reverse_index(mdx_path, index_dir)
    con = open_index(db)
    if _index_has_reverse(db):
        rev = suffix[::-1]
        nrev = norm_key(suffix)[::-1]
        rows = con.execute(
            _SUFFIX_REV_SQL,
            (rev, rev + _MAX_CODEPOINT, nrev, nrev + _MAX_CODEPOINT, limit),
        ).fetchall()
    else:
        like = "%" + _escape_like(suffix)
        nlike = "%" + _escape_like(norm_key(suffix))
        rows = con.execute(_SUFFIX_LIKE_SQL, (like, nlike, limit)).fetchall()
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
