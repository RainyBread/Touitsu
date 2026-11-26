from __future__ import annotations

import hashlib
import json
import sqlite3
from pathlib import Path

from .ops import atomic

TYPE_TAGS = [
    "pitch",
    "thesaurus",
    "ja_ja",
    "ja_zh",
    "zh_ja",
    "dual",
    "grammar",
    "kanji",
    "etymology",
    "other",
]

_TAG_RULES: list[tuple[str, tuple[str, ...]]] = [
    ("pitch", ("アクセント", "音調", "発音")),
    ("thesaurus", ("類語", "類義", "シソーラス", "語感")),
    ("dual", ("双解",)),
    ("ja_ja", ("国語", "日日", "明鏡", "大辞林", "広辞苑", "新明解", "日本語大辞典", "大辞泉")),
    ("ja_zh", ("日汉", "日漢")),
    ("zh_ja", ("中日", "汉日", "漢日")),
    ("grammar", ("文型", "句型", "文法", "语法", "てにをは", "JLPT", "表現文型", "複合動詞")),
    ("kanji", ("漢字", "漢辞海", "漢検", "漢和")),
    ("etymology", ("語源",)),
]


def infer_tags(name: str) -> list[str]:
    tags = [tag for tag, kws in _TAG_RULES if any(kw in name for kw in kws)]
    return tags or ["other"]


def tags_match(dict_tags: list[str], wanted: list[str], mode: str = "any") -> bool:
    """Pure: does a dictionary's tags satisfy the wanted filter?

    mode 'any' => intersection non-empty; 'all' => wanted is a subset.
    Empty wanted always matches.
    """
    if not wanted:
        return True
    have = set(dict_tags)
    want = set(wanted)
    if mode == "all":
        return want <= have
    return bool(want & have)


def dict_id_for(mdx_path: str | Path) -> str:
    return hashlib.sha1(str(Path(mdx_path).resolve()).encode("utf-8")).hexdigest()[:12]


def _connect(db_path: str | Path) -> sqlite3.Connection:
    db_path = Path(db_path)
    db_path.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(db_path)
    con.row_factory = sqlite3.Row
    con.execute(
        "CREATE TABLE IF NOT EXISTS dicts("
        "id TEXT PRIMARY KEY, name TEXT, dir TEXT, mdx_path TEXT, "
        "mdd_path TEXT, css_path TEXT, tags TEXT, groups TEXT, "
        "enabled INTEGER DEFAULT 1, user_modified INTEGER DEFAULT 0)"
    )
    cols = {r["name"] for r in con.execute("PRAGMA table_info(dicts)")}
    if "priority" not in cols:
        con.execute("ALTER TABLE dicts ADD COLUMN priority INTEGER DEFAULT 0")
        con.execute(
            "UPDATE dicts SET priority = rowid WHERE priority = 0 OR priority IS NULL"
        )
        con.commit()
    return con


def _row_to_dict(row: sqlite3.Row) -> dict:
    d = dict(row)
    d["tags"] = json.loads(d["tags"])
    d["groups"] = json.loads(d["groups"])
    d["enabled"] = bool(d["enabled"])
    d["user_modified"] = bool(d["user_modified"])
    d["priority"] = d.get("priority", 0)
    return d


@atomic
def scan_catalog(source_dirs: list[str], catalog_db: str) -> list[dict]:
    """Scan dictionary folders (read-only) and register mdx/mdd/css bundles."""
    con = _connect(catalog_db)
    found = []
    for src in source_dirs:
        root = Path(src)
        if not root.is_dir():
            continue
        for mdx in sorted(root.rglob("*.mdx")):
            folder = mdx.parent
            mdd = mdx.with_suffix(".mdd")
            css = mdx.with_suffix(".css")
            did = dict_id_for(mdx)
            name = mdx.stem
            existing = con.execute(
                "SELECT * FROM dicts WHERE id=?", (did,)
            ).fetchone()
            if existing is not None and existing["user_modified"]:
                tags = json.loads(existing["tags"])
                groups = json.loads(existing["groups"])
                enabled = existing["enabled"]
            else:
                tags = infer_tags(name)
                groups = [root.name]
                enabled = 1
            con.execute(
                "INSERT INTO dicts(id,name,dir,mdx_path,mdd_path,css_path,tags,groups,enabled) "
                "VALUES(?,?,?,?,?,?,?,?,?) "
                "ON CONFLICT(id) DO UPDATE SET name=excluded.name, dir=excluded.dir, "
                "mdx_path=excluded.mdx_path, mdd_path=excluded.mdd_path, "
                "css_path=excluded.css_path, tags=excluded.tags, groups=excluded.groups",
                (
                    did,
                    name,
                    str(folder),
                    str(mdx.resolve()),
                    str(mdd.resolve()) if mdd.exists() else None,
                    str(css.resolve()) if css.exists() else None,
                    json.dumps(tags, ensure_ascii=False),
                    json.dumps(groups, ensure_ascii=False),
                    enabled,
                ),
            )
            found.append(did)
    con.commit()
    rows = [_row_to_dict(r) for r in con.execute("SELECT * FROM dicts ORDER BY name")]
    con.close()
    return rows


@atomic
def list_dictionaries(catalog_db: str) -> list[dict]:
    """List all registered dictionaries with tags and groups."""
    con = _connect(catalog_db)
    rows = [_row_to_dict(r) for r in con.execute("SELECT * FROM dicts ORDER BY name")]
    con.close()
    return rows


@atomic
def update_dictionary(
    catalog_db: str,
    dict_id: str,
    tags: list[str] | None = None,
    groups: list[str] | None = None,
    enabled: bool | None = None,
) -> dict:
    """Edit tags/groups/enabled state of one dictionary (marks user_modified)."""
    con = _connect(catalog_db)
    row = con.execute("SELECT * FROM dicts WHERE id=?", (dict_id,)).fetchone()
    if row is None:
        con.close()
        raise KeyError(dict_id)
    new_tags = tags if tags is not None else json.loads(row["tags"])
    new_groups = groups if groups is not None else json.loads(row["groups"])
    new_enabled = int(enabled) if enabled is not None else row["enabled"]
    con.execute(
        "UPDATE dicts SET tags=?, groups=?, enabled=?, user_modified=1 WHERE id=?",
        (
            json.dumps(new_tags, ensure_ascii=False),
            json.dumps(new_groups, ensure_ascii=False),
            new_enabled,
            dict_id,
        ),
    )
    con.commit()
    out = _row_to_dict(
        con.execute("SELECT * FROM dicts WHERE id=?", (dict_id,)).fetchone()
    )
    con.close()
    return out


def _bundle(mdx: Path, root: Path) -> dict:
    mdd = mdx.with_suffix(".mdd")
    css = mdx.with_suffix(".css")
    name = mdx.stem
    return {
        "id": dict_id_for(mdx),
        "name": name,
        "dir": str(mdx.parent),
        "mdx_path": str(mdx.resolve()),
        "mdd_path": str(mdd.resolve()) if mdd.exists() else None,
        "css_path": str(css.resolve()) if css.exists() else None,
        "tags": infer_tags(name),
        "groups": [root.name],
    }


@atomic
def scan_folder(path: str, catalog_db: str | None = None) -> dict:
    """Scan a folder (read-only) and return an import preview, no registration.

    Raises ValueError with actionable messages for missing dir / no mdx /
    permission errors. Marks conflicts against the existing catalog.
    """
    root = Path(path)
    if not root.exists():
        raise ValueError(f"目录不存在：{path}")
    if not root.is_dir():
        raise ValueError(f"不是文件夹：{path}")
    try:
        mdxs = sorted(root.rglob("*.mdx"))
    except PermissionError:
        raise ValueError(f"无法读取：{path}（权限不足）")
    if not mdxs:
        raise ValueError(f"未发现 .mdx 文件：{path}")
    existing_ids, existing_names = set(), {}
    if catalog_db:
        con = _connect(catalog_db)
        for r in con.execute("SELECT id, name FROM dicts"):
            existing_ids.add(r["id"])
            existing_names[r["name"]] = r["id"]
        con.close()
    items = []
    for mdx in mdxs:
        item = _bundle(mdx, root)
        if item["id"] in existing_ids:
            item["conflict"] = "duplicate"
        elif item["name"] in existing_names:
            item["conflict"] = "name_clash"
        else:
            item["conflict"] = None
        items.append(item)
    return {"folder": str(root.resolve()), "items": items, "count": len(items)}


@atomic
def import_dictionaries(
    catalog_db: str, items: list[dict], conflict: str = "skip"
) -> dict:
    """Register selected preview items. conflict: skip | overwrite | coexist."""
    con = _connect(catalog_db)
    next_priority = (
        con.execute("SELECT COALESCE(MAX(priority), 0) FROM dicts").fetchone()[0] + 1
    )
    imported, skipped, overwritten, ids = 0, 0, 0, []
    used_names = {
        r["name"] for r in con.execute("SELECT name FROM dicts")
    }
    for item in items:
        mdx_path = item.get("mdx_path")
        if not mdx_path:
            skipped += 1
            continue
        did = dict_id_for(mdx_path)
        action = item.get("conflict_action", conflict)
        existing = con.execute("SELECT * FROM dicts WHERE id=?", (did,)).fetchone()
        name = item.get("name") or Path(mdx_path).stem
        tags = item.get("tags") or infer_tags(name)
        groups = item.get("groups") or [Path(mdx_path).parent.parent.name]
        if existing is not None:
            if action == "overwrite":
                con.execute(
                    "UPDATE dicts SET name=?, tags=?, groups=?, user_modified=0 WHERE id=?",
                    (name, json.dumps(tags, ensure_ascii=False),
                     json.dumps(groups, ensure_ascii=False), did),
                )
                overwritten += 1
                ids.append(did)
            else:
                skipped += 1
            continue
        if name in used_names and action == "coexist":
            base, k = name, 2
            while name in used_names:
                name = f"{base} ({k})"
                k += 1
        mdd = item.get("mdd_path")
        css = item.get("css_path")
        con.execute(
            "INSERT INTO dicts(id,name,dir,mdx_path,mdd_path,css_path,tags,groups,enabled,priority) "
            "VALUES(?,?,?,?,?,?,?,?,1,?)",
            (did, name, str(Path(mdx_path).parent), mdx_path, mdd, css,
             json.dumps(tags, ensure_ascii=False), json.dumps(groups, ensure_ascii=False),
             next_priority),
        )
        used_names.add(name)
        next_priority += 1
        imported += 1
        ids.append(did)
    con.commit()
    con.close()
    return {"imported": imported, "skipped": skipped, "overwritten": overwritten, "ids": ids}


@atomic
def batch_toggle(catalog_db: str, ids: list[str], enabled: bool) -> dict:
    """Enable/disable many dictionaries at once."""
    con = _connect(catalog_db)
    n = 0
    for did in ids:
        cur = con.execute(
            "UPDATE dicts SET enabled=?, user_modified=1 WHERE id=?", (int(enabled), did)
        )
        n += cur.rowcount
    con.commit()
    con.close()
    return {"updated": n}


@atomic
def set_priority(catalog_db: str, ordered_ids: list[str]) -> dict:
    """Persist drag order: priority = index in ordered_ids."""
    con = _connect(catalog_db)
    for i, did in enumerate(ordered_ids):
        con.execute("UPDATE dicts SET priority=? WHERE id=?", (i, did))
    con.commit()
    con.close()
    return {"updated": len(ordered_ids)}