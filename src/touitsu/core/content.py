"""Lazy per-dictionary content index (SQLite FTS5, trigram tokenizer).

The normal lookup index intentionally stores headwords only. This module is a
separate, opt-in index for definition-body search, so smart lookup stays fast
and a missing/partial content index can never slow down normal queries.

Output lives at ``data/index/<dict_id>.content.db``. The index is rebuilt from
the source MDX and records source path/mtime/size in ``meta``; a changed source
is reported as stale instead of silently returning old text.
"""
from __future__ import annotations

import html as html_mod
import os
import re
import sqlite3
import time
from pathlib import Path

from .identity import dict_id_for
from .mdxio import LazyMDict, _replace_with_retry
from .ops import atomic
from .text import html_to_text

CONTENT_SCHEMA_VERSION = 1
_FTS_TABLE = "entries_fts"
_LIKE_ESCAPE_RE = re.compile(r"([\\%_])")


class ContentIndexMissing(Exception):
    """Raised when a search targets a dictionary without a current index."""


def content_index_path(mdx_path: str | Path, index_dir: str | Path) -> Path:
    return Path(index_dir) / f"{dict_id_for(mdx_path)}.content.db"


def _ro_connect(db_path: Path) -> sqlite3.Connection:
    return sqlite3.connect(f"{db_path.resolve().as_uri()}?mode=ro", uri=True)


def _meta(con: sqlite3.Connection) -> dict:
    try:
        return dict(con.execute("SELECT k, v FROM meta"))
    except sqlite3.DatabaseError:
        return {}


def _is_current(meta: dict, mdx_path: Path) -> bool:
    try:
        st = mdx_path.stat()
    except OSError:
        return False
    return (
        meta.get("source_path") == str(mdx_path.resolve())
        and meta.get("source_mtime") == str(st.st_mtime)
        and meta.get("source_size") == str(st.st_size)
        and meta.get("schema_version") == str(CONTENT_SCHEMA_VERSION)
    )


@atomic
def content_status(mdx_path: str, index_dir: str) -> dict:
    """Report whether a current content index exists, without building it."""
    path = content_index_path(mdx_path, index_dir)
    if not path.exists():
        return {
            "indexed": False, "current": False, "stale": False,
            "path": str(path), "entries": 0,
        }
    try:
        con = _ro_connect(path)
        try:
            meta = _meta(con)
            has_fts = con.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",
                (_FTS_TABLE,),
            ).fetchone() is not None
            count = (
                con.execute(f"SELECT COUNT(*) FROM {_FTS_TABLE}").fetchone()[0]
                if has_fts else 0
            )
        finally:
            con.close()
        current = bool(has_fts and _is_current(meta, Path(mdx_path)))
        return {
            "indexed": True,
            "current": current,
            "stale": not current,
            "path": str(path),
            "entries": int(count),
            "built_at": meta.get("built_at"),
        }
    except sqlite3.DatabaseError as exc:
        return {
            "indexed": True, "current": False, "stale": True,
            "path": str(path), "entries": 0, "error": str(exc),
        }


@atomic
def build_content_index(
    mdx_path: str,
    index_dir: str,
    progress=None,
    cancel=None,
    force: bool = False,
) -> dict:
    """Build or refresh one dictionary's FTS5 content index.

    The build reads every record, strips HTML, and writes a temp DB before an
    atomic replace. A cancel/error leaves the previous usable index untouched.
    """
    src = Path(mdx_path)
    db_path = content_index_path(src, index_dir)
    existing = content_status(str(src), index_dir)
    if existing.get("current") and not force:
        return {
            "mdx_path": str(src), "path": str(db_path),
            "entries": existing.get("entries", 0), "skipped": True,
        }
    db_path.parent.mkdir(parents=True, exist_ok=True)
    reader = LazyMDict(str(src))
    keys = list(dict.fromkeys(reader.keys()))
    total = len(keys)
    tmp = db_path.with_name(f".{db_path.name}.{os.getpid()}.{time.time_ns()}.tmp")
    try:
        tmp.unlink()
    except OSError:
        pass
    con = sqlite3.connect(tmp)
    skipped_errors = 0
    skipped_redirects = 0
    try:
        con.execute("PRAGMA journal_mode=OFF")
        con.execute("PRAGMA synchronous=OFF")
        con.execute(
            f"CREATE VIRTUAL TABLE {_FTS_TABLE} USING fts5("
            "key UNINDEXED, body, tokenize='trigram')"
        )
        con.execute("CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)")
        batch = []
        done = 0
        for key in keys:
            if cancel is not None:
                cancel()
            try:
                html = "<hr>".join(reader.get_html(key))
            except Exception:
                skipped_errors += 1
                html = ""
            if html.strip().startswith("@@@LINK="):
                # Redirects have no searchable definition of their own.
                skipped_redirects += 1
                html = ""
            body = html_to_text(html)
            if body:
                batch.append((key, body))
            done += 1
            if len(batch) >= 1000:
                con.executemany(
                    f"INSERT INTO {_FTS_TABLE}(key, body) VALUES(?,?)", batch
                )
                batch = []
            if progress is not None and (done % 500 == 0 or done == total):
                progress("建立正文索引", done, total, 100.0 * done / max(1, total))
        if batch:
            con.executemany(
                f"INSERT INTO {_FTS_TABLE}(key, body) VALUES(?,?)", batch
            )
        st = src.stat()
        meta = {
            "source_path": str(src.resolve()),
            "source_mtime": str(st.st_mtime),
            "source_size": str(st.st_size),
            "schema_version": str(CONTENT_SCHEMA_VERSION),
            "built_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
            "num_entries": str(
                con.execute(f"SELECT COUNT(*) FROM {_FTS_TABLE}").fetchone()[0]
            ),
        }
        con.executemany("INSERT OR REPLACE INTO meta VALUES(?,?)", meta.items())
        con.commit()
    except Exception:
        con.close()
        try:
            tmp.unlink()
        except OSError:
            pass
        raise
    con.close()
    _replace_with_retry(tmp, db_path)
    return {
        "mdx_path": str(src),
        "path": str(db_path),
        "entries": int(meta["num_entries"]),
        "skipped": skipped_errors,
        "skipped_errors": skipped_errors,
        "skipped_redirects": skipped_redirects,
        "total_keys": total,
        "skipped_build": False,
    }


def _fts_phrase(query: str) -> str:
    return '"' + query.replace('"', '""') + '"'


def _mark_like_snippet(text: str, query: str, radius: int = 48) -> str:
    # Reuse the text helper but import lazily to keep module imports small.
    from .text import snippet_for
    return snippet_for(text, query, radius=radius)


def _escape_snippet(snippet: str) -> str:
    escaped = html_mod.escape(snippet or "")
    return (
        escaped.replace("&lt;mark&gt;", "<mark>")
        .replace("&lt;/mark&gt;", "</mark>")
    )


@atomic
def search_content(
    mdx_path: str,
    index_dir: str,
    query: str,
    limit: int = 5,
) -> dict:
    """Search definition text; raises ContentIndexMissing if not built/stale."""
    q = (query or "").strip()
    if not q:
        return {"query": q, "items": [], "total": 0}
    status = content_status(mdx_path, index_dir)
    if not status.get("current"):
        raise ContentIndexMissing(str(mdx_path))
    path = Path(status["path"])
    limit = max(1, min(int(limit), 20))
    con = _ro_connect(path)
    try:
        if len(q) >= 3:
            sql = (
                f"SELECT key, snippet({_FTS_TABLE}, 1, '<mark>', '</mark>', '…', 32) "
                f"FROM {_FTS_TABLE} WHERE {_FTS_TABLE} MATCH ? "
                f"ORDER BY bm25({_FTS_TABLE}) LIMIT ?"
            )
            rows = con.execute(sql, (_fts_phrase(q), limit)).fetchall()
            items = [
                {"key": row[0], "snippet": _escape_snippet(row[1])}
                for row in rows
            ]
        else:
            # FTS5 trigram cannot match 1-2 characters. Keep short common
            # Japanese queries working via a bounded LIKE scan; document it as
            # the slower fallback instead of silently returning no results.
            like = "%" + _LIKE_ESCAPE_RE.sub(r"\\\1", q) + "%"
            rows = con.execute(
                f"SELECT key, body FROM {_FTS_TABLE} "
                "WHERE body LIKE ? ESCAPE '\\' LIMIT ?",
                (like, limit),
            ).fetchall()
            items = [
                {"key": row[0], "snippet": _mark_like_snippet(row[1], q)}
                for row in rows
            ]
        total = con.execute(f"SELECT COUNT(*) FROM {_FTS_TABLE}").fetchone()[0]
    finally:
        con.close()
    return {"query": q, "items": items, "total": total, "short_query": len(q) < 3}


@atomic
def rebuild_all_content(
    dictionaries: list[dict],
    index_dir: str,
    progress=None,
    cancel=None,
) -> dict:
    """Build content indexes for a list of catalog dictionary dicts."""
    built = []
    selected = [d for d in dictionaries if d.get("mdx_path") and d.get("available", True)]
    count = max(1, len(selected))
    for i, d in enumerate(selected):
        if cancel is not None:
            cancel()
        phase = f"正文索引：{d['name']}"
        if progress is not None:
            progress(phase, i, count, 100.0 * i / count)

        def scoped(_inner_phase, done, total, percent=None, _i=i, _name=d["name"]):
            # build_content_index reports 0–100% for one dictionary. Map it
            # into this job's overall 0–100% so the first dictionary ending at
            # 100% no longer makes the whole job look finished at 12%.
            if total:
                fraction = max(0.0, min(1.0, float(done) / float(total)))
            elif percent is not None:
                fraction = max(0.0, min(1.0, float(percent) / 100.0))
            else:
                fraction = 0.0
            if progress is not None:
                # done/total stay at dictionary granularity; the phase string
                # carries the current dictionary's entry count.
                label = f"正文索引：{_name}"
                if total:
                    label += f"（{done}/{total} 词条）"
                progress(
                    label, _i, count,
                    100.0 * (_i + fraction) / count,
                )

        stats = build_content_index(
            d["mdx_path"], index_dir,
            progress=scoped,
            cancel=cancel,
        )
        built.append({"dict_id": d["id"], **stats})
        if progress is not None:
            progress(phase, i + 1, count, 100.0 * (i + 1) / count)
    if progress is not None:
        progress("完成", len(selected), len(selected), 100.0)
    return {"content_indexes": built}
