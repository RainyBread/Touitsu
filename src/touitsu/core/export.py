"""Anki CSV/ZIP export from current lookup results.

The CSV is deliberately plain text (not dictionary HTML), so a card can be
reviewed and edited outside Touitsu. With ``include_audio`` the result is a
ZIP containing ``anki.csv`` plus ``media/``; the CSV uses Anki's
``[sound:filename]`` syntax.
"""
from __future__ import annotations

import csv
import hashlib
import io
import re
import sqlite3
import time
import zipfile
from pathlib import Path
from urllib.parse import unquote

from . import lookup
from .japanese import katakana_to_hiragana
from .mdxio import index_path_for, legacy_index_path_for
from .ops import atomic
from .readings import has_kanji
from .text import html_to_text

MAX_ITEMS = 500
MAX_DEFINITION_CHARS = 12000
MAX_TOTAL_AUDIO_BYTES = 50 * 1024 * 1024
MAX_AUDIO_PER_ENTRY = 12
_AUDIO_REF_RE = re.compile(
    r"""(?:sound://|<(?:audio|source)\b[^>]*?\bsrc=["'])([^"'\s>]+)""",
    re.I,
)
_AUDIO_EXT_RE = re.compile(r"\.(mp3|wav|ogg|m4a|spx|aac|opus|flac)$", re.I)
_SAFE_NAME_RE = re.compile(r"[^0-9A-Za-z._-]+")
_IS_KANA_RE = re.compile(r"^[぀-ヿー・〜～\s]+$")


def _reading_for(d: dict, key: str, index_dir: str) -> str:
    """Read the prebuilt readings table without triggering a UniDic build."""
    if _IS_KANA_RE.match(key or ""):
        return katakana_to_hiragana(key)
    if not has_kanji(key or ""):
        return ""
    mdx = d.get("mdx_path")
    if not mdx:
        return ""
    dbs = [
        index_path_for(mdx, index_dir),
        legacy_index_path_for(mdx, index_dir),
    ]
    for db in dbs:
        if not db.exists():
            continue
        try:
            con = sqlite3.connect(f"{db.resolve().as_uri()}?mode=ro", uri=True)
            try:
                has = con.execute(
                    "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'"
                ).fetchone()
                if not has:
                    continue
                row = con.execute(
                    "SELECT reading_norm FROM readings WHERE key=?", (key,)
                ).fetchone()
                if row and row[0]:
                    return row[0]
            finally:
                con.close()
        except sqlite3.DatabaseError:
            continue
    return ""


def _normalize_resource_name(ref: str) -> str:
    name = unquote(ref or "").strip()
    low = name.lower()
    if low.startswith("sound://"):
        name = name[8:]
    elif low.startswith("file://"):
        name = name[7:]
    elif low.startswith("file:"):
        name = name[5:]
    return name.replace("\\", "/").lstrip("/")


def _find_audio(d: dict, name: str) -> bytes | None:
    mdd_paths = d.get("mdd_paths") or ([d["mdd_path"]] if d.get("mdd_path") else [])
    for mdd in mdd_paths:
        try:
            data = lookup.get_resource(mdd, name)
        except Exception:
            data = None
        if data:
            return data
    base = Path(d.get("dir") or "")
    if base.is_dir():
        target = (base / name).resolve()
        if target.is_relative_to(base.resolve()) and target.is_file():
            try:
                return target.read_bytes()
            except OSError:
                return None
    return None


def _audio_name(dict_id: str, resource_name: str) -> str:
    suffix = Path(resource_name).suffix.lower()
    if not suffix or not _AUDIO_EXT_RE.fullmatch(suffix):
        suffix = ".bin"
    digest = hashlib.sha1(f"{dict_id}:{resource_name}".encode("utf-8")).hexdigest()[:10]
    return f"{dict_id[:6]}_{digest}{suffix}".replace("-", "_")


def _entry_html(d: dict, key: str) -> str:
    reader = lookup.get_reader(d["mdx_path"])
    parts = reader.get_html(key)
    if not parts:
        raise ValueError(f"词条不存在：{key}")
    # The card iframe resolves @@@LINK aliases while rendering; the export
    # used to write the raw redirect line into the Definition field. Follow
    # the same alias chain here (and for every part of a multi-entry record).
    return "<hr>".join(lookup._resolve_link(reader, part) for part in parts)


def _csv_bytes(rows: list[dict]) -> bytes:
    buf = io.StringIO(newline="")
    writer = csv.DictWriter(
        buf,
        fieldnames=["Word", "Reading", "Definition", "Dictionary", "Tags", "Audio"],
        lineterminator="\n",
    )
    writer.writeheader()
    for row in rows:
        writer.writerow(row)
    # BOM keeps Excel on Windows from guessing a legacy local encoding.
    return ("﻿" + buf.getvalue()).encode("utf-8")


@atomic
def anki_export(
    items: list[dict],
    dictionaries: list[dict],
    index_dir: str,
    include_audio: bool = False,
) -> dict:
    """Build a CSV (or CSV+media ZIP) for selected ``{dict_id,key}`` items."""
    if not items:
        raise ValueError("没有选择词条")
    if len(items) > MAX_ITEMS:
        raise ValueError(f"一次最多导出 {MAX_ITEMS} 条词条")
    seen = set()
    selected = []
    for item in items:
        did = str(item.get("dict_id") or "")
        key = str(item.get("key") or "").strip()
        if not did or not key or (did, key) in seen:
            continue
        seen.add((did, key))
        selected.append((did, key))
    if not selected:
        raise ValueError("没有有效词条")

    by_id = {d["id"]: d for d in dictionaries}
    rows = []
    media: dict[str, bytes] = {}
    missing: list[str] = []
    audio_count = 0
    total_audio = 0
    for did, key in selected:
        d = by_id.get(did)
        if not d:
            missing.append(f"{did}:{key}")
            continue
        html = _entry_html(d, key)
        audio_tags: list[str] = []
        if include_audio:
            seen_resources: set[str] = set()
            for match in _AUDIO_REF_RE.finditer(html):
                if len(audio_tags) >= MAX_AUDIO_PER_ENTRY:
                    break
                resource_name = _normalize_resource_name(match.group(1))
                if not resource_name or resource_name in seen_resources:
                    continue
                seen_resources.add(resource_name)
                data = _find_audio(d, resource_name)
                if not data or total_audio + len(data) > MAX_TOTAL_AUDIO_BYTES:
                    continue
                name = _audio_name(did, resource_name)
                media[name] = data
                total_audio += len(data)
                audio_count += 1
                audio_tags.append(f"[sound:{name}]")
        rows.append({
            "Word": key,
            "Reading": _reading_for(d, key, index_dir),
            "Definition": html_to_text(html, max_chars=MAX_DEFINITION_CHARS),
            "Dictionary": d.get("name", ""),
            "Tags": " ".join(d.get("tags") or []),
            "Audio": " ".join(audio_tags),
        })

    stamp = time.strftime("%Y%m%d-%H%M%S")
    if not include_audio or not media:
        # The settings hint promises CSV when the selected entries have no
        # playable media. Returning a ZIP with an empty media/ folder made the
        # result look broken.
        return {
            "content": _csv_bytes(rows),
            "filename": f"touitsu-anki-{stamp}.csv",
            "media_type": "text/csv; charset=utf-8",
            "notes": len(rows),
            "audio": 0,
            "missing": missing,
        }

    zip_buf = io.BytesIO()
    with zipfile.ZipFile(zip_buf, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("anki.csv", _csv_bytes(rows))
        for name, data in media.items():
            zf.writestr(f"media/{name}", data)
        zf.writestr(
            "README.txt",
            "Touitsu Anki export\n"
            "1. Import anki.csv as a custom note type (Word, Reading, Definition, Dictionary, Tags, Audio).\n"
            "2. Put files from media/ into your Anki collection.media folder (or import them with a deck).\n"
            "3. The Audio field uses [sound:filename] syntax.\n"
            f"Notes: {len(rows)}; audio files: {len(media)}\n",
        )
    return {
        "content": zip_buf.getvalue(),
        "filename": f"touitsu-anki-{stamp}.zip",
        "media_type": "application/zip",
        "notes": len(rows),
        "audio": audio_count,
        "missing": missing,
    }
