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
    return con


def _row_to_dict(row: sqlite3.Row) -> dict:
    d = dict(row)
    d["tags"] = json.loads(d["tags"])
    d["groups"] = json.loads(d["groups"])
    d["enabled"] = bool(d["enabled"])
    d["user_modified"] = bool(d["user_modified"])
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