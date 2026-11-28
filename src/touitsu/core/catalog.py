from __future__ import annotations

import json
import sqlite3
import time
from pathlib import Path

from .identity import dict_id_for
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

# Columns that are copied between dicts and dicts_archive.
_DICT_COLUMNS = (
    "id", "name", "dir", "mdx_path", "mdd_path", "css_path",
    "tags", "groups", "enabled", "user_modified", "priority",
    "css_paths", "mdd_paths", "allow_scripts",
)


def infer_tags(name: str) -> list[str]:
    tags = [tag for tag, kws in _TAG_RULES if any(kw in name for kw in kws)]
    return tags or ["other"]


def tags_match(dict_tags: list[str], wanted: list[str], mode: str = "any") -> bool:
    """Pure: does a dictionary's tags satisfy the wanted filter?

    Union semantics: a dictionary matches when it has *any* wanted tag.
    ``mode`` is kept for API compatibility but ignored; the former ``all``
    intersection made multi-tag selection look like "the word must exist in
    every selected dictionary", which is not how lookup works.
    Empty wanted always matches.
    """
    if not wanted:
        return True
    return bool(set(dict_tags) & set(wanted))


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
    additions = {
        "priority": "INTEGER DEFAULT 0",
        "css_paths": "TEXT",
        "mdd_paths": "TEXT",
        "allow_scripts": "INTEGER",
    }
    for column, decl in additions.items():
        if column not in cols:
            con.execute(f"ALTER TABLE dicts ADD COLUMN {column} {decl}")
    if "priority" not in cols:
        con.execute(
            "UPDATE dicts SET priority = rowid WHERE priority = 0 OR priority IS NULL"
        )
    con.execute(
        "CREATE TABLE IF NOT EXISTS dicts_archive("
        "id TEXT PRIMARY KEY, name TEXT, dir TEXT, mdx_path TEXT, "
        "mdd_path TEXT, css_path TEXT, tags TEXT, groups TEXT, "
        "enabled INTEGER, user_modified INTEGER, priority INTEGER, "
        "css_paths TEXT, mdd_paths TEXT, allow_scripts INTEGER, "
        "deleted_at TEXT)"
    )
    con.execute(
        "CREATE TABLE IF NOT EXISTS dicts_ignored("
        "id TEXT PRIMARY KEY, mdx_path TEXT, name TEXT, ignored_at TEXT)"
    )
    con.execute(
        "CREATE TABLE IF NOT EXISTS catalog_meta(k TEXT PRIMARY KEY, v TEXT)"
    )
    con.commit()
    return con


def _json_list(raw, fallback: list[str] | None = None) -> list[str]:
    if raw is None:
        return list(fallback or [])
    try:
        value = json.loads(raw)
    except (TypeError, ValueError, json.JSONDecodeError):
        return list(fallback or [])
    return [str(x) for x in value] if isinstance(value, list) else list(fallback or [])


def _row_to_dict(row: sqlite3.Row) -> dict:
    d = dict(row)
    d["tags"] = _json_list(d.get("tags"), ["other"])
    d["groups"] = _json_list(d.get("groups"))
    css_fallback = [d["css_path"]] if d.get("css_path") else []
    mdd_fallback = [d["mdd_path"]] if d.get("mdd_path") else []
    d["css_paths"] = _json_list(d.get("css_paths"), css_fallback)
    d["mdd_paths"] = _json_list(d.get("mdd_paths"), mdd_fallback)
    d["enabled"] = bool(d["enabled"])
    d["user_modified"] = bool(d["user_modified"])
    d["priority"] = d.get("priority", 0)
    raw_scripts = d.get("allow_scripts")
    d["allow_scripts"] = None if raw_scripts is None else bool(raw_scripts)
    mdx = Path(d["mdx_path"]).resolve() if d.get("mdx_path") else None
    d["available"] = bool(mdx and mdx.is_file())
    d["missing"] = not d["available"]
    return d


def discover_assets(mdx_path: str | Path) -> dict:
    """Discover all sibling CSS and MDD volumes for one mdx."""
    mdx = Path(mdx_path)
    folder = mdx.parent
    stem = mdx.stem
    css = sorted(
        (p.resolve() for p in folder.glob("*.css") if p.is_file()),
        key=lambda p: p.name.lower(),
    )
    volumes: list[Path] = []
    primary = mdx.with_suffix(".mdd")
    if primary.exists():
        volumes.append(primary.resolve())
    for p in folder.glob(f"{stem}.*.mdd"):
        if p.is_file() and p.name.lower() != primary.name.lower():
            volumes.append(p.resolve())
    volumes = sorted(set(volumes), key=lambda p: p.name.lower())
    return {
        "css_paths": [str(p) for p in css],
        "css_path": str(css[0]) if css else None,
        "mdd_paths": [str(p) for p in volumes],
        "mdd_path": str(volumes[0]) if volumes else None,
    }


def _bundle(mdx: Path, root: Path) -> dict:
    assets = discover_assets(mdx)
    name = mdx.stem
    return {
        "id": dict_id_for(mdx),
        "name": name,
        "dir": str(mdx.parent),
        "mdx_path": str(mdx.resolve()),
        "tags": infer_tags(name),
        # Group = the source root (mdicts / mdict2), not each dictionary's
        # own folder: one-folder-per-dictionary roots otherwise create dozens
        # of single-dictionary "groups" instead of a useful library group.
        "groups": [root.name],
        "available": True,
        "missing": False,
        **assets,
    }


def _ignored_sets(con: sqlite3.Connection) -> tuple[set[str], set[str]]:
    ids, paths = set(), set()
    for row in con.execute("SELECT id, mdx_path FROM dicts_ignored"):
        ids.add(row["id"])
        try:
            paths.add(str(Path(row["mdx_path"]).resolve()))
        except (OSError, TypeError):
            pass
    return ids, paths


def _is_ignored(mdx: Path, did: str, ignored_ids: set[str], ignored_paths: set[str]) -> bool:
    try:
        resolved = str(mdx.resolve())
    except OSError:
        resolved = str(mdx)
    return did in ignored_ids or resolved in ignored_paths


@atomic
def scan_catalog(source_dirs: list[str], catalog_db: str) -> list[dict]:
    """Scan dictionary folders (read-only) and register mdx/mdd/css bundles."""
    con = _connect(catalog_db)
    ignored_ids, ignored_paths = _ignored_sets(con)
    for src in source_dirs:
        root = Path(src)
        if not root.is_dir():
            continue
        for mdx in sorted(root.rglob("*.mdx")):
            did = dict_id_for(mdx)
            if _is_ignored(mdx, did, ignored_ids, ignored_paths):
                continue
            assets = discover_assets(mdx)
            existing = con.execute("SELECT * FROM dicts WHERE id=?", (did,)).fetchone()
            if existing is not None and existing["user_modified"]:
                tags = _json_list(existing["tags"], infer_tags(mdx.stem))
                groups = _json_list(existing["groups"], [root.name])
                enabled = existing["enabled"]
            else:
                tags = infer_tags(mdx.stem)
                groups = [root.name]
                enabled = 1
            if existing is None:
                con.execute(
                    "INSERT INTO dicts(id,name,dir,mdx_path,mdd_path,css_path,tags,groups,"
                    "enabled,priority,css_paths,mdd_paths) "
                    "VALUES(?,?,?,?,?,?,?,?,?,"
                    "(SELECT COALESCE(MAX(priority),0)+1 FROM dicts),?,?)",
                    (
                        did, mdx.stem, str(mdx.parent), str(mdx.resolve()),
                        assets["mdd_path"], assets["css_path"],
                        json.dumps(tags, ensure_ascii=False),
                        json.dumps(groups, ensure_ascii=False),
                        enabled,
                        json.dumps(assets["css_paths"], ensure_ascii=False),
                        json.dumps(assets["mdd_paths"], ensure_ascii=False),
                    ),
                )
            else:
                con.execute(
                    "UPDATE dicts SET name=?, dir=?, mdx_path=?, mdd_path=?, css_path=?, "
                    "tags=?, groups=?, enabled=?, css_paths=?, mdd_paths=? WHERE id=?",
                    (
                        mdx.stem, str(mdx.parent), str(mdx.resolve()),
                        assets["mdd_path"], assets["css_path"],
                        json.dumps(tags, ensure_ascii=False),
                        json.dumps(groups, ensure_ascii=False),
                        enabled,
                        json.dumps(assets["css_paths"], ensure_ascii=False),
                        json.dumps(assets["mdd_paths"], ensure_ascii=False),
                        did,
                    ),
                )
    con.commit()
    rows = [
        _row_to_dict(r)
        for r in con.execute("SELECT * FROM dicts ORDER BY priority, name")
    ]
    con.close()
    return rows


@atomic
def get_storage_version(catalog_db: str) -> int:
    """Return the catalog storage schema version (1 = legacy), no migration."""
    if not Path(catalog_db).exists():
        return 1
    try:
        con = sqlite3.connect(catalog_db)
        try:
            row = con.execute(
                "SELECT v FROM catalog_meta WHERE k='storage_version'"
            ).fetchone()
        except sqlite3.DatabaseError:
            row = None
        con.close()
    except sqlite3.DatabaseError:
        return 1
    try:
        return int(row[0]) if row else 1
    except (TypeError, ValueError):
        return 1


def list_dictionaries_readonly(catalog_db: str) -> list[dict]:
    """Read minimal catalog rows without adding columns (dry-run safe)."""
    if not Path(catalog_db).exists():
        return []
    try:
        con = sqlite3.connect(catalog_db)
        con.row_factory = sqlite3.Row
        try:
            rows = list(con.execute("SELECT * FROM dicts"))
        except sqlite3.DatabaseError:
            rows = []
        con.close()
    except sqlite3.DatabaseError:
        return []
    out = []
    for row in rows:
        d = dict(row)
        d.setdefault("id", "")
        d.setdefault("name", "")
        d.setdefault("dir", "")
        d.setdefault("mdx_path", "")
        d["groups"] = _json_list(d.get("groups"))
        d["available"] = bool(
            d.get("mdx_path") and Path(str(d["mdx_path"])).is_file()
        )
        out.append(d)
    return out


@atomic
def set_storage_version(catalog_db: str, version: int) -> None:
    """Persist the catalog storage schema version."""
    con = _connect(catalog_db)
    con.execute(
        "INSERT OR REPLACE INTO catalog_meta(k,v) VALUES('storage_version',?)",
        (str(int(version)),),
    )
    con.commit()
    con.close()


@atomic
def migrate_groups(catalog_db: str, source_roots: list[str]) -> dict:
    """One-time: unmodified single-folder groups become their source-root name."""
    roots = [Path(r).resolve() for r in source_roots if r]
    con = _connect(catalog_db)
    changed = 0
    for row in con.execute("SELECT id, dir, groups, user_modified FROM dicts"):
        if row["user_modified"]:
            continue
        groups = _json_list(row["groups"])
        if len(groups) != 1 or groups[0] != Path(row["dir"]).name:
            continue
        directory = Path(row["dir"]).resolve()
        root = next(
            (r for r in roots if directory.is_relative_to(r)),
            None,
        )
        if root is None:
            continue
        con.execute(
            "UPDATE dicts SET groups=? WHERE id=?",
            (json.dumps([root.name], ensure_ascii=False), row["id"]),
        )
        changed += 1
    con.commit()
    con.close()
    return {"changed": changed, "root_names": sorted(r.name for r in roots)}


@atomic
def list_dictionaries(catalog_db: str) -> list[dict]:
    """List all registered dictionaries with tags/groups/asset availability."""
    con = _connect(catalog_db)
    rows = [
        _row_to_dict(r)
        for r in con.execute("SELECT * FROM dicts ORDER BY priority, name")
    ]
    con.close()
    return rows


@atomic
def update_dictionary(
    catalog_db: str,
    dict_id: str,
    tags: list[str] | None = None,
    groups: list[str] | None = None,
    enabled: bool | None = None,
    allow_scripts: bool | None = None,
    script_mode: str | None = None,
) -> dict:
    """Edit tags/groups/enabled/script-override of one dictionary."""
    con = _connect(catalog_db)
    row = con.execute("SELECT * FROM dicts WHERE id=?", (dict_id,)).fetchone()
    if row is None:
        con.close()
        raise KeyError(dict_id)
    new_tags = tags if tags is not None else _json_list(row["tags"], ["other"])
    new_groups = groups if groups is not None else _json_list(row["groups"])
    new_tags = _clean_list(new_tags)
    new_groups = _clean_list(new_groups)
    new_enabled = int(enabled) if enabled is not None else row["enabled"]
    if script_mode is not None:
        if script_mode not in ("inherit", "allow", "deny"):
            con.close()
            raise ValueError("script_mode 仅支持 inherit/allow/deny")
        new_scripts = (
            None if script_mode == "inherit"
            else int(script_mode == "allow")
        )
    else:
        new_scripts = (
            int(allow_scripts) if allow_scripts is not None else row["allow_scripts"]
        )
    con.execute(
        "UPDATE dicts SET tags=?, groups=?, enabled=?, allow_scripts=?, user_modified=1 "
        "WHERE id=?",
        (
            json.dumps(new_tags, ensure_ascii=False),
            json.dumps(new_groups, ensure_ascii=False),
            new_enabled,
            new_scripts,
            dict_id,
        ),
    )
    con.commit()
    out = _row_to_dict(
        con.execute("SELECT * FROM dicts WHERE id=?", (dict_id,)).fetchone()
    )
    con.close()
    return out


def _clean_list(items) -> list[str]:
    out: list[str] = []
    for item in items or []:
        text = str(item).strip()
        if text and text not in out:
            out.append(text[:120])
    return out


@atomic
def scan_folder(path: str, catalog_db: str | None = None) -> dict:
    """Scan a folder (read-only) and return an import preview, no registration."""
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
    ignored_ids, ignored_paths = set(), set()
    if catalog_db:
        con = _connect(catalog_db)
        for r in con.execute("SELECT id, name FROM dicts"):
            existing_ids.add(r["id"])
            existing_names[r["name"]] = r["id"]
        ignored_ids, ignored_paths = _ignored_sets(con)
        con.close()
    items = []
    for mdx in mdxs:
        item = _bundle(mdx, root)
        if _is_ignored(mdx, item["id"], ignored_ids, ignored_paths):
            item["conflict"] = "ignored"
            item["ignored"] = True
        elif item["id"] in existing_ids:
            item["conflict"] = "duplicate"
        elif item["name"] in existing_names:
            item["conflict"] = "name_clash"
        else:
            item["conflict"] = None
        item["ignored"] = bool(item.get("ignored"))
        items.append(item)
    return {"folder": str(root.resolve()), "items": items, "count": len(items)}


@atomic
def import_dictionaries(
    catalog_db: str,
    items: list[dict],
    conflict: str = "skip",
    allow_ignored: bool = False,
) -> dict:
    """Register selected preview items. conflict: skip | overwrite | coexist.

    The API must never pass client-supplied paths directly; it should use
    ``import_from_folder`` so the server re-scans and validates the folder.
    """
    if conflict not in ("skip", "overwrite", "coexist"):
        raise ValueError(f"未知冲突策略：{conflict}")
    con = _connect(catalog_db)
    ignored_ids, ignored_paths = _ignored_sets(con)
    next_priority = (
        con.execute("SELECT COALESCE(MAX(priority), 0) FROM dicts").fetchone()[0] + 1
    )
    imported, skipped, overwritten, ids, errors = 0, 0, 0, [], []
    used_names = {r["name"] for r in con.execute("SELECT name FROM dicts")}
    for item in items:
        mdx_raw = item.get("mdx_path")
        if not mdx_raw:
            skipped += 1
            errors.append({"name": item.get("name"), "error": "缺少 mdx_path"})
            continue
        mdx = Path(mdx_raw)
        if not mdx.is_file() or mdx.suffix.lower() != ".mdx":
            skipped += 1
            errors.append({"name": item.get("name"), "error": "mdx 不存在或不是 .mdx"})
            continue
        did = dict_id_for(mdx)
        if _is_ignored(mdx, did, ignored_ids, ignored_paths) and not allow_ignored:
            skipped += 1
            errors.append({"name": item.get("name"), "error": "该词典已被忽略/移除"})
            continue
        if allow_ignored:
            con.execute("DELETE FROM dicts_ignored WHERE id=?", (did,))
        assets = discover_assets(mdx)
        name = item.get("name") or mdx.stem
        tags = _clean_list(item.get("tags") or infer_tags(name))
        groups = _clean_list(item.get("groups") or [mdx.parent.name])
        action = item.get("conflict_action", conflict)
        existing = con.execute("SELECT * FROM dicts WHERE id=?", (did,)).fetchone()
        if existing is not None:
            if action == "overwrite":
                con.execute(
                    "UPDATE dicts SET name=?, dir=?, mdx_path=?, mdd_path=?, css_path=?, "
                    "tags=?, groups=?, enabled=1, css_paths=?, mdd_paths=?, user_modified=0 "
                    "WHERE id=?",
                    (
                        name, str(mdx.parent), str(mdx.resolve()),
                        assets["mdd_path"], assets["css_path"],
                        json.dumps(tags, ensure_ascii=False),
                        json.dumps(groups, ensure_ascii=False),
                        json.dumps(assets["css_paths"], ensure_ascii=False),
                        json.dumps(assets["mdd_paths"], ensure_ascii=False),
                        did,
                    ),
                )
                overwritten += 1
                ids.append(did)
            else:
                skipped += 1
            continue
        # Same-name different source: only coexist may rename automatically.
        if name in used_names and action != "coexist":
            skipped += 1
            errors.append({"name": name, "error": "同名但不同源；请共存或先移除旧词典"})
            continue
        if name in used_names and action == "coexist":
            base, k = name, 2
            while name in used_names:
                name = f"{base} ({k})"
                k += 1
        con.execute(
            "INSERT INTO dicts(id,name,dir,mdx_path,mdd_path,css_path,tags,groups,"
            "enabled,priority,css_paths,mdd_paths) "
            "VALUES(?,?,?,?,?,?,?,?,1,?,?,?)",
            (
                did, name, str(mdx.parent), str(mdx.resolve()),
                assets["mdd_path"], assets["css_path"],
                json.dumps(tags, ensure_ascii=False),
                json.dumps(groups, ensure_ascii=False),
                next_priority,
                json.dumps(assets["css_paths"], ensure_ascii=False),
                json.dumps(assets["mdd_paths"], ensure_ascii=False),
            ),
        )
        used_names.add(name)
        next_priority += 1
        imported += 1
        ids.append(did)
    con.commit()
    con.close()
    return {
        "imported": imported, "skipped": skipped, "overwritten": overwritten,
        "ids": ids, "errors": errors,
    }


@atomic
def import_from_folder(
    catalog_db: str,
    folder: str,
    ids: list[str] | None = None,
    conflict: str = "skip",
    allow_ignored: bool = False,
) -> dict:
    """Re-scan ``folder`` server-side and import only the selected ids."""
    preview = scan_folder(folder, catalog_db)
    wanted = set(ids or [])
    items = [
        item for item in preview["items"]
        if not wanted or item["id"] in wanted or item["mdx_path"] in wanted
    ]
    if wanted and not items:
        raise ValueError("没有可导入的所选词典")
    return import_dictionaries(catalog_db, items, conflict, allow_ignored)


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
    """Persist drag order: priority = index in ordered_ids.

    Reject duplicate ids so a stale/racy client cannot interleave two
    dictionaries at the same priority. Unknown ids are ignored by SQLite but
    reported separately for an actionable UI error.
    """
    if len(set(ordered_ids)) != len(ordered_ids):
        raise ValueError("ordered_ids 含重复词典 id")
    con = _connect(catalog_db)
    known = {
        row[0] for row in con.execute("SELECT id FROM dicts")
    }
    unknown = [did for did in ordered_ids if did not in known]
    for i, did in enumerate(ordered_ids):
        con.execute("UPDATE dicts SET priority=? WHERE id=?", (i, did))
    con.commit()
    con.close()
    return {"updated": len(ordered_ids) - len(unknown), "unknown": unknown}


@atomic
def delete_dictionaries(
    catalog_db: str,
    ids: list[str],
    index_dir: str | None = None,
    cleanup_indexes: bool = False,
    hard: bool = False,
) -> dict:
    """Remove dictionaries from the active catalog, never touching source files.

    Rows are archived (tags/groups/enabled/priority preserved) and a tombstone
    prevents the next startup scan from re-adding them. ``hard`` drops the
    archive metadata but keeps the tombstone until explicitly rediscovered.
    """
    con = _connect(catalog_db)
    deleted, indexes_removed, skipped = 0, 0, 0
    stamp = time.strftime("%Y-%m-%dT%H:%M:%S")
    for did in ids:
        row = con.execute("SELECT * FROM dicts WHERE id=?", (did,)).fetchone()
        if row is None:
            skipped += 1
            continue
        if not hard:
            cols = ",".join(_DICT_COLUMNS)
            values = ",".join("?" for _ in _DICT_COLUMNS)
            con.execute(
                f"INSERT OR REPLACE INTO dicts_archive({cols},deleted_at) "
                f"VALUES({values},?)",
                tuple(row[c] for c in _DICT_COLUMNS) + (stamp,),
            )
        else:
            con.execute("DELETE FROM dicts_archive WHERE id=?", (did,))
        con.execute(
            "INSERT OR REPLACE INTO dicts_ignored(id,mdx_path,name,ignored_at) "
            "VALUES(?,?,?,?)",
            (did, row["mdx_path"], row["name"], stamp),
        )
        con.execute("DELETE FROM dicts WHERE id=?", (did,))
        deleted += 1
        if cleanup_indexes and index_dir:
            stem = Path(row["mdx_path"]).stem
            for path in (
                Path(index_dir) / f"{did}.keys.db",
                Path(index_dir) / f"{stem}.keys.db",
                Path(index_dir) / f"{did}.content.db",
            ):
                try:
                    if path.is_file():
                        path.unlink()
                        indexes_removed += 1
                except OSError:
                    pass
    con.commit()
    con.close()
    return {
        "deleted": deleted, "indexes_removed": indexes_removed,
        "skipped": skipped,
    }


@atomic
def restore_dictionaries(catalog_db: str, ids: list[str]) -> dict:
    """Restore archived rows whose source still exists and whose id is free."""
    con = _connect(catalog_db)
    restored, skipped = 0, 0
    for did in ids:
        row = con.execute("SELECT * FROM dicts_archive WHERE id=?", (did,)).fetchone()
        if row is None:
            skipped += 1
            continue
        if not row["mdx_path"] or not Path(row["mdx_path"]).is_file():
            skipped += 1
            continue
        if con.execute("SELECT 1 FROM dicts WHERE id=?", (did,)).fetchone():
            skipped += 1
            continue
        cols = ",".join(_DICT_COLUMNS)
        values = ",".join("?" for _ in _DICT_COLUMNS)
        con.execute(
            f"INSERT INTO dicts({cols}) VALUES({values})",
            tuple(row[c] for c in _DICT_COLUMNS),
        )
        con.execute("DELETE FROM dicts_archive WHERE id=?", (did,))
        con.execute("DELETE FROM dicts_ignored WHERE id=?", (did,))
        restored += 1
    con.commit()
    con.close()
    return {"restored": restored, "skipped": skipped}


@atomic
def allow_rediscover(catalog_db: str, ids: list[str]) -> dict:
    """Remove tombstones so the next scan may re-import these paths."""
    con = _connect(catalog_db)
    n = 0
    for did in ids:
        cur = con.execute("DELETE FROM dicts_ignored WHERE id=?", (did,))
        n += cur.rowcount
    con.commit()
    con.close()
    return {"allowed": n}


@atomic
def list_removed(catalog_db: str) -> list[dict]:
    """Archived/tombstoned dictionaries for the settings restore UI."""
    con = _connect(catalog_db)
    archived = {r["id"]: dict(r) for r in con.execute("SELECT * FROM dicts_archive")}
    out = []
    for row in con.execute("SELECT * FROM dicts_ignored ORDER BY ignored_at DESC"):
        item = archived.pop(row["id"], None)
        if item is None:
            item = {
                "id": row["id"], "name": row["name"], "mdx_path": row["mdx_path"],
                "tags": "[]", "groups": "[]", "enabled": 0,
                "priority": 0, "allow_scripts": None,
            }
        item["deleted_at"] = row["ignored_at"]
        item["archived"] = row["id"] in {r["id"] for r in con.execute("SELECT id FROM dicts_archive")}
        out.append(item)
    con.close()
    return out
