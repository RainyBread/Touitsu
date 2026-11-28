"""Frequency ranking: dictionary coverage plus optional real corpus counts.

The bundled default is still the coverage proxy: a word's count is how many
enabled dictionaries contain it. A user-supplied corpus can be imported into
the same ``frequency.db``; it never overwrites the coverage table, so the UI
can fall back when a word or the corpus is missing.

Supported corpus inputs: JSONL/JSON objects, CSV/TSV with a header, and plain
TSV/TXT rows ``word<TAB>count[<TAB>rank]``. The first column is the headword;
counts/ranks are optional.
"""
from __future__ import annotations

import csv
import io
import json
import re
import sqlite3
import time
from collections import Counter
from pathlib import Path

from .catalog import list_dictionaries
from .japanese import norm_key
from .mdxio import ensure_key_index
from .ops import atomic

_WORD_FIELDS = ("word", "term", "headword", "surface", "key")
_COUNT_FIELDS = ("count", "frequency", "freq", "occurrences", "n")
_RANK_FIELDS = ("rank", "order", "position")
_SPACE_RE = re.compile(r"\s+")


def _ensure_tables(con: sqlite3.Connection) -> None:
    con.execute(
        "CREATE TABLE IF NOT EXISTS freq(word_norm TEXT PRIMARY KEY, dict_count INTEGER)"
    )
    con.execute(
        "CREATE TABLE IF NOT EXISTS corpus("
        "word_norm TEXT PRIMARY KEY, count INTEGER, rank INTEGER, source TEXT)"
    )
    con.execute("CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT)")


def _first_field(record: dict, names: tuple[str, ...]) -> object:
    lowered = {str(k).strip().lower(): v for k, v in record.items()}
    for name in names:
        value = lowered.get(name)
        if value not in (None, ""):
            return value
    return None


def _as_int(value: object, default: int | None = None) -> int | None:
    if value in (None, ""):
        return default
    try:
        return int(float(str(value).replace(",", "").strip()))
    except (TypeError, ValueError):
        return default


def _parse_json_records(path: Path, encoding: str) -> list[tuple[str, int, int | None]]:
    text = path.read_text(encoding=encoding, errors="replace")
    if path.suffix.lower() in (".jsonl", ".ndjson"):
        records = []
        for line in text.splitlines():
            if line.strip():
                records.append(json.loads(line))
    else:
        data = json.loads(text)
        records = data.get("entries") or data.get("data") if isinstance(data, dict) else data
    out = []
    for record in records or []:
        if not isinstance(record, dict):
            continue
        word = _first_field(record, _WORD_FIELDS)
        if word is None:
            continue
        out.append((
            str(word).strip(),
            _as_int(_first_field(record, _COUNT_FIELDS), 1) or 1,
            _as_int(_first_field(record, _RANK_FIELDS)),
        ))
    return out


def _parse_delimited(path: Path, encoding: str) -> list[tuple[str, int, int | None]]:
    text = path.read_text(encoding=encoding, errors="replace")
    lines = [line for line in text.splitlines() if line.strip()]
    if not lines:
        return []
    first = lines[0]
    delimiter = "\t" if ("\t" in first or path.suffix.lower() == ".tsv") else ","
    rows = list(csv.reader(io.StringIO(text), delimiter=delimiter))
    if not rows:
        return []
    header = {cell.strip().lower() for cell in rows[0]}
    has_header = bool(header & (set(_WORD_FIELDS) | set(_COUNT_FIELDS) | set(_RANK_FIELDS)))
    if has_header:
        header_map = [cell.strip().lower() for cell in rows[0]]
        body = rows[1:]
    else:
        header_map = []
        body = rows
    out = []
    for row in body:
        if not row or not row[0].strip():
            continue
        if has_header:
            record = {header_map[i]: row[i] for i in range(min(len(header_map), len(row)))}
            word = _first_field(record, _WORD_FIELDS)
            if word is None:
                continue
            count = _as_int(_first_field(record, _COUNT_FIELDS), 1) or 1
            rank = _as_int(_first_field(record, _RANK_FIELDS))
        else:
            word = row[0].strip()
            count = _as_int(row[1], 1) if len(row) > 1 else 1
            rank = _as_int(row[2]) if len(row) > 2 else None
            count = count or 1
        out.append((str(word), count, rank))
    return out


def _parse_plain(path: Path, encoding: str) -> list[tuple[str, int, int | None]]:
    out = []
    for line in path.read_text(encoding=encoding, errors="replace").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = _SPACE_RE.split(line)
        if len(parts) == 1:
            out.append((parts[0], 1, None))
            continue
        out.append((parts[0], _as_int(parts[1], 1) or 1, _as_int(parts[2]) if len(parts) > 2 else None))
    return out


def _parse_corpus(path: Path, encoding: str) -> list[tuple[str, int, int | None]]:
    suffix = path.suffix.lower()
    if suffix in (".json", ".jsonl", ".ndjson"):
        return _parse_json_records(path, encoding)
    if suffix in (".csv", ".tsv"):
        return _parse_delimited(path, encoding)
    return _parse_plain(path, encoding)


@atomic
def import_corpus(
    corpus_path: str,
    freq_db: str,
    source: str = "",
    encoding: str = "utf-8",
) -> dict:
    """Import a user-supplied corpus list into frequency.db (additive/replace by source)."""
    src = Path(corpus_path)
    if not src.is_file():
        raise FileNotFoundError(str(src))
    raw = _parse_corpus(src, encoding)
    source_name = source.strip() or src.stem
    merged: dict[str, dict] = {}
    skipped = 0
    for word, count, rank in raw:
        key = norm_key(str(word).strip())
        if not key:
            skipped += 1
            continue
        item = merged.setdefault(key, {"count": 0, "rank": None})
        item["count"] += max(0, count)
        if rank and (item["rank"] is None or rank < item["rank"]):
            item["rank"] = rank
    if not merged:
        raise ValueError("语料文件没有可识别的词条")
    # Fill missing ranks by descending count; explicit ranks stay authoritative.
    missing = [k for k, v in merged.items() if v["rank"] is None]
    if missing:
        start = max((v["rank"] or 0) for v in merged.values()) + 1
        for offset, key in enumerate(
            sorted(missing, key=lambda k: (-merged[k]["count"], k)), start
        ):
            merged[key]["rank"] = offset

    out = Path(freq_db)
    out.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(out)
    try:
        _ensure_tables(con)
        con.execute("DELETE FROM corpus WHERE source=?", (source_name,))
        con.executemany(
            "INSERT OR REPLACE INTO corpus(word_norm,count,rank,source) VALUES(?,?,?,?)",
            [
                (key, item["count"], item["rank"], source_name)
                for key, item in merged.items()
            ],
        )
        con.execute(
            "INSERT OR REPLACE INTO meta VALUES('corpus_updated_at',?)",
            (str(int(time.time())),),
        )
        con.execute(
            "INSERT OR REPLACE INTO meta VALUES('corpus_source',?)",
            (source_name,),
        )
        con.commit()
    finally:
        con.close()
    return {
        "words": len(merged),
        "skipped": skipped,
        "source": source_name,
        "output_db": str(out),
    }


def corpus_status(freq_db: str | Path) -> dict:
    p = Path(freq_db)
    if not p.exists():
        return {"built": False, "words": 0, "source": ""}
    try:
        con = sqlite3.connect(f"{p.resolve().as_uri()}?mode=ro", uri=True)
        try:
            has = con.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='corpus'"
            ).fetchone()
            if not has:
                return {"built": False, "words": 0, "source": ""}
            count = con.execute("SELECT COUNT(*) FROM corpus").fetchone()[0]
            meta = dict(con.execute("SELECT k, v FROM meta"))
            return {
                "built": count > 0,
                "words": count,
                "source": meta.get("corpus_source", ""),
                "updated_at": meta.get("corpus_updated_at"),
            }
        finally:
            con.close()
    except sqlite3.DatabaseError as exc:
        return {"built": False, "words": 0, "source": "", "error": str(exc)}


def _old_corpus(out: Path) -> tuple[list[tuple], dict]:
    if not out.exists():
        return [], {}
    try:
        con = sqlite3.connect(f"{out.resolve().as_uri()}?mode=ro", uri=True)
        try:
            has = con.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='corpus'"
            ).fetchone()
            rows = list(con.execute("SELECT word_norm,count,rank,source FROM corpus")) if has else []
            meta = {
                k: v for k, v in con.execute("SELECT k,v FROM meta")
                if k.startswith("corpus_")
            }
            return rows, meta
        finally:
            con.close()
    except sqlite3.DatabaseError:
        return [], {}


@atomic
def build_frequency_index(index_dir: str, catalog_db: str, output_db: str) -> dict:
    """Aggregate normalized-headword coverage; preserve an imported corpus."""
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
    corpus_rows, corpus_meta = _old_corpus(out)
    tmp = out.with_suffix(".tmp")
    if tmp.exists():
        tmp.unlink()
    con = sqlite3.connect(tmp)
    try:
        _ensure_tables(con)
        con.executemany("INSERT INTO freq VALUES(?,?)", counts.items())
        if corpus_rows:
            con.executemany(
                "INSERT OR REPLACE INTO corpus(word_norm,count,rank,source) VALUES(?,?,?,?)",
                corpus_rows,
            )
        meta = [
            ("built_at", str(int(time.time()))),
            ("total_dicts", str(dicts_used)),
            ("words", str(len(counts))),
        ]
        meta.extend(corpus_meta.items())
        con.executemany("INSERT OR REPLACE INTO meta VALUES(?,?)", meta)
        con.commit()
    finally:
        con.close()
    tmp.replace(out)
    return {
        "words": len(counts),
        "dicts": dicts_used,
        "corpus_words": len(corpus_rows),
        "output_db": str(out),
    }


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


def corpus_map(freq_db: str | Path) -> dict:
    p = Path(freq_db)
    if not p.exists():
        return {}
    try:
        con = sqlite3.connect(f"{p.resolve().as_uri()}?mode=ro", uri=True)
        try:
            return {
                w: {"count": c, "rank": r, "source": s}
                for w, c, r, s in con.execute(
                    "SELECT word_norm, count, rank, source FROM corpus"
                )
            }
        finally:
            con.close()
    except sqlite3.DatabaseError:
        return {}


def rank_by_frequency(items: list, freq: dict, key_fn) -> list:
    """Pure: stable-sort items by descending coverage frequency."""
    return sorted(items, key=lambda it: -freq.get(norm_key(key_fn(it)), 0))


def rank_by_corpus(items: list, corpus: dict, key_fn) -> list:
    """Stable-sort by corpus rank/count; words missing from corpus keep order."""
    def key(pair):
        idx, item = pair
        hit = corpus.get(norm_key(key_fn(item)))
        if not hit:
            return (1, 10**9, 0, idx)
        return (0, int(hit.get("rank") or 10**9), -int(hit.get("count") or 0), idx)

    return [item for _, item in sorted(enumerate(items), key=key)]


@atomic
def frequency_reference(
    words: list[str], freq_db: str, index_dir: str, catalog_db: str
) -> list[dict]:
    """Fast per-word reference (PK lookups, NOT full-map load).

    Returns coverage count plus optional real-corpus count/rank; callers can
    display both and fall back to coverage when the corpus is absent.
    """
    norms: dict[str, str] = {}
    for w in words:
        n = norm_key(w)
        if n:
            norms[n] = w
    if not norms:
        return []
    counts: dict[str, int] = {}
    corpus: dict[str, dict] = {}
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
            try:
                for kn, c, rank, source in con.execute(
                    f"SELECT word_norm,count,rank,source FROM corpus "
                    f"WHERE word_norm IN ({ph})",
                    list(norms),
                ):
                    corpus[kn] = {"count": c, "rank": rank, "source": source}
            except sqlite3.DatabaseError:
                pass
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
    out = []
    for n, w in norms.items():
        hit = corpus.get(n) or {}
        out.append({
            "headword": w,
            "dict_id": anchor.get(n),
            "source_anchor": f"{anchor.get(n) or ''}:{w}",
            "count": counts.get(n, 0),
            "corpus_count": hit.get("count", 0),
            "corpus_rank": hit.get("rank"),
            "corpus_source": hit.get("source", ""),
        })
    return out
