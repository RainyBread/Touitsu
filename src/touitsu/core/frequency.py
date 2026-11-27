"""Word-frequency ranking via dictionary-coverage proxy.

No external frequency corpus is bundled and UniDic CWJ has no frequency
field, so frequency is approximated by **how many enabled dictionaries
contain a headword** (common words appear in many dictionaries). This
reuses the existing per-dictionary key indexes; no MeCab or external data.
A real corpus frequency list can replace/augment this later (open-questions #8).
"""
from __future__ import annotations

import sqlite3
import time
from collections import Counter
from pathlib import Path

from .catalog import list_dictionaries
from .japanese import norm_key
from .mdxio import ensure_key_index
from .ops import atomic


@atomic
def build_frequency_index(index_dir: str, catalog_db: str, output_db: str) -> dict:
    """Aggregate normalized-headword coverage across enabled dictionaries."""
    counts: Counter = Counter()
    dicts_used = 0
    for d in list_dictionaries(catalog_db):
        if not d["enabled"] or not d.get("available", True):
            continue
        try:
            db = ensure_key_index(d["mdx_path"], index_dir)
        except (OSError, ValueError):
            continue
        con = sqlite3.connect(f"{db.resolve().as_uri()}?mode=ro", uri=True)
        try:
            for (kn,) in con.execute("SELECT DISTINCT key_norm FROM keys"):
                if kn:
                    counts[kn] += 1
        finally:
            con.close()
        dicts_used += 1
    out = Path(output_db)
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_suffix(".tmp")
    if tmp.exists():
        tmp.unlink()
    con = sqlite3.connect(tmp)
    con.execute("CREATE TABLE freq(word_norm TEXT PRIMARY KEY, dict_count INTEGER)")
    con.executemany("INSERT INTO freq VALUES(?,?)", counts.items())
    con.execute("CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)")
    con.executemany(
        "INSERT INTO meta VALUES(?,?)",
        [
            ("built_at", str(int(time.time()))),
            ("total_dicts", str(dicts_used)),
            ("words", str(len(counts))),
        ],
    )
    con.commit()
    con.close()
    tmp.replace(out)
    return {"words": len(counts), "dicts": dicts_used, "output_db": str(out)}


def ensure_frequency_index(index_dir: str, catalog_db: str, output_db: str) -> Path:
    out = Path(output_db)
    if not out.exists():
        build_frequency_index(index_dir, catalog_db, output_db)
    return out


def frequency_map(freq_db: str | Path) -> dict:
    p = Path(freq_db)
    if not p.exists():
        return {}
    con = sqlite3.connect(f"{p.resolve().as_uri()}?mode=ro", uri=True)
    try:
        return {w: c for w, c in con.execute("SELECT word_norm, dict_count FROM freq")}
    finally:
        con.close()


def rank_by_frequency(items: list, freq: dict, key_fn) -> list:
    """Pure: stable-sort items by descending frequency of key_fn(item)."""
    return sorted(items, key=lambda it: -freq.get(norm_key(key_fn(it)), 0))


@atomic
def frequency_reference(
    words: list[str], freq_db: str, index_dir: str, catalog_db: str
) -> list[dict]:
    """Fast per-word reference (PK lookups, NOT full-map load).

    Returns [{headword, dict_id, source_anchor, count}] for idle async display.
    Reference only — never used to order the suggestion hot path.
    """
    norms: dict[str, str] = {}
    for w in words:
        n = norm_key(w)
        if n:
            norms[n] = w
    if not norms:
        return []
    counts: dict[str, int] = {}
    p = Path(freq_db)
    if p.exists():
        con = sqlite3.connect(f"{p.resolve().as_uri()}?mode=ro", uri=True)
        try:
            ph = ",".join("?" * len(norms))
            for kn, c in con.execute(
                f"SELECT word_norm, dict_count FROM freq WHERE word_norm IN ({ph})",
                list(norms),
            ):
                counts[kn] = c
        finally:
            con.close()
    anchor: dict[str, str] = {}
    for d in list_dictionaries(catalog_db):
        if not d["enabled"] or not d.get("available", True):
            continue
        remaining = [n for n in norms if n not in anchor]
        if not remaining:
            break
        try:
            db = ensure_key_index(d["mdx_path"], index_dir)
        except (OSError, ValueError):
            continue
        con = sqlite3.connect(f"{db.resolve().as_uri()}?mode=ro", uri=True)
        try:
            ph = ",".join("?" * len(remaining))
            for (kn,) in con.execute(
                f"SELECT key_norm FROM keys WHERE key_norm IN ({ph}) GROUP BY key_norm",
                remaining,
            ):
                anchor[kn] = d["id"]
        finally:
            con.close()
    return [
        {
            "headword": w,
            "dict_id": anchor.get(n),
            "source_anchor": f"{anchor.get(n) or ''}:{w}",
            "count": counts.get(n, 0),
        }
        for n, w in norms.items()
    ]