"""Read-only batch helpers for agent/MCP workflows.

These are still atomic ops: they use catalog filters and the same per-dictionary
key index as lookup, then return a compact, source-anchored list. They do not
write dictionaries or mutate catalog state.
"""
from __future__ import annotations

from . import catalog, lookup
from .mdxio import ensure_key_index, open_index
from .ops import atomic
from .text import html_to_text

_MAX_LIMIT = 1000


def _csv(value: str) -> list[str]:
    return [part.strip() for part in (value or "").split(",") if part.strip()]


@atomic
def list_entries(
    catalog_db: str,
    index_dir: str,
    tags: str = "",
    groups: str = "",
    dicts: str = "",
    prefix: str = "",
    limit: int = 200,
) -> dict:
    """List enabled entries with first-sense text and a stable source anchor.

    ``tags`` uses the same union semantics as lookup. ``prefix`` filters
    headwords by the normalized prefix index. The returned ``source_anchor``
    is ``<dict_id>:<key>``; the caller can feed it back to ``lookup_exact``.
    """
    tag_filter = _csv(tags)
    group_filter = set(_csv(groups))
    id_filter = set(_csv(dicts))
    targets = [
        d for d in catalog.list_dictionaries(catalog_db)
        if d.get("enabled") and d.get("available", True)
        and (not id_filter or d["id"] in id_filter)
        and catalog.tags_match(d.get("tags") or [], tag_filter)
        and (not group_filter or group_filter & set(d.get("groups") or []))
    ]
    cap = max(1, min(int(limit), _MAX_LIMIT))
    entries = []
    per_dict = max(1, cap // max(1, len(targets)))
    for d in targets:
        try:
            db = ensure_key_index(d["mdx_path"], index_dir)
            con = open_index(db)
            if prefix:
                lo = prefix
                hi = prefix + "\U0010FFFF"
                rows = con.execute(
                    "SELECT DISTINCT key FROM keys "
                    "WHERE (key >= ? AND key < ?) "
                    "OR (key_norm >= ? AND key_norm < ?) "
                    "ORDER BY key LIMIT ?",
                    (lo, hi, lo, hi, per_dict),
                ).fetchall()
            else:
                rows = con.execute(
                    "SELECT DISTINCT key FROM keys ORDER BY key LIMIT ?",
                    (per_dict,),
                ).fetchall()
            con.close()
            reader = lookup.get_reader(d["mdx_path"])
            for row in rows:
                key = row["key"]
                parts = reader.get_html(key)
                if not parts:
                    continue
                text = html_to_text("<hr>".join(parts), max_chars=320)
                entries.append({
                    "dict_id": d["id"],
                    "dictionary": d["name"],
                    "tags": d.get("tags") or [],
                    "key": key,
                    "first_sense": text,
                    "source_anchor": f"{d['id']}:{key}",
                    "entry_link": f"entry://{key}",
                })
                if len(entries) >= cap:
                    break
        except Exception:
            # One unavailable/broken dictionary must not hide the rest.
            continue
        if len(entries) >= cap:
            break
    return {
        "entries": entries,
        "total": len(entries),
        "limit": cap,
        "truncated": len(entries) >= cap,
        "source": "touitsu:list_entries",
    }
