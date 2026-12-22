from __future__ import annotations

import copy
import html as html_mod
import importlib.util
import mimetypes
import platform
import re
import secrets
import sqlite3
import sys
import threading
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from pathlib import Path
from typing import Any
from urllib.parse import quote, unquote, urlsplit

from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from ..core import catalog, compat, config, content, export as export_core, frequency, fsbrowse, jobs, lookup, migrate, network, pitch, readings, recommend, repair, tags, tokenizer
from ..core.japanese import deinflect, katakana_to_hiragana, norm_key
from ..core.mdxio import (
    _index_has_reverse,
    _index_schema_version,
    ensure_key_index,
    index_path_for,
    legacy_index_path_for,
)
from ..core.trim import trim_candidates

ROOT = Path(__file__).resolve().parents[3]

_SOUND_RE = re.compile(r"""sound://([^"'\s>]+)""")
_ENTRY_RE = re.compile(r"""(href=["'])entry://([^"']+)(["'])""", re.I)
_IMG_RE = re.compile(r"""(<img\b[^>]*?\bsrc=["'])(?!https?:|data:|/api/)([^"']+)(["'])""", re.I)
_LINK_RE = re.compile(r"<link\b[^>]*>", re.I)
_CSS_URL_RE = re.compile(r"""url\(\s*(['"]?)([^'")]+)\1\s*\)""", re.I)
_SRC_RE = re.compile(
    r"""<(audio|video|source)\b([^>]*?)\bsrc=(["'])(?!https?:|data:|blob:|/api/)([^"']+)\3""",
    re.I,
)
_POSTER_RE = re.compile(
    r"""\bposter=(["'])(?!https?:|data:|blob:|/api/)([^"']+)\1""", re.I
)
_SRCSET_RE = re.compile(r"""\bsrcset=(["'])([^"']*)\1""", re.I)
_STYLE_ATTR_RE = re.compile(r"""\bstyle=(["'])(.*?)\1""", re.I | re.S)
_STYLE_BLOCK_RE = re.compile(r"(<style\b[^>]*>)(.*?)(</style\s*>)", re.I | re.S)
_DEPRECATION_HEADERS = {
    "Deprecation": "true",
    "Sunset": "Sat, 31 Jan 2027 00:00:00 GMT",
}
_TAG_RE = re.compile(r"<[^>]+>", re.S)
_SCRIPT_RE = re.compile(r"<script\b[^>]*>.*?</script\s*>", re.S | re.I)
_STYLE_RE = re.compile(r"<style\b[^>]*>.*?</style\s*>", re.S | re.I)

# Resource files that must never be served from a dictionary folder: they
# are either source containers or active content that could run same-origin.
_BLOCKED_RESOURCE_EXTS = {
    ".mdx", ".mdd", ".db", ".json", ".html", ".htm", ".xhtml", ".xml",
    ".xsl", ".xslt", ".js", ".mjs", ".pdf",
}
# SVG can be active when navigated directly; serve it as an image with a
# restrictive CSP rather than allowing same-origin script execution.
_ACTIVE_IMAGE_EXTS = {".svg"}


def _csv_list(text: str) -> list[str]:
    return [part.strip() for part in (text or "").split(",") if part.strip()]


def _resource_name(ref: str) -> str:
    """Normalize an HTML/CSS resource reference to an MDD member name.

    Kobo-produced dictionaries commonly write ``file://images/x.png``. The
    ``file:`` scheme is part of the dictionary's markup, not an absolute URL:
    stripping it is what makes the image resolvable inside the MDD. Other
    schemes are left untouched so the caller's absolute-URL guards still see
    them.
    """
    name = unquote(ref or "").strip()
    low = name.lower()
    if low.startswith("file://"):
        name = name[7:]
    elif low.startswith("file:"):
        name = name[5:]
    return name.replace("\\", "/").lstrip("/")


def html_to_snippet(html: str, limit: int = 160) -> str:
    """Plain-text excerpt for parent-page UI (never assign HTML in parent)."""
    text = _SCRIPT_RE.sub(" ", html or "")
    text = _STYLE_RE.sub(" ", text)
    text = _TAG_RE.sub(" ", text)
    text = html_mod.unescape(text)
    return re.sub(r"\s+", " ", text).strip()[:limit]


def peek_rank(tags) -> int:
    """Default dictionary preference for the selection Peek card.

    Chinese-Japanese / dual-language dictionaries first, then Japanese
    definitions, then character/etymology/other, then grammar/thesaurus;
    accent-only dictionaries last. Reading and pitch already come from
    UniDic, so a pitch entry is the least useful first preview.
    """
    t = set(tags or [])
    if t & {"ja_zh", "dual"}:
        return 0
    if "ja_ja" in t and "pitch" not in t:
        return 1
    if t & {"zh_ja", "kanji", "etymology", "other"}:
        return 2
    if "grammar" in t:
        return 3
    if "thesaurus" in t:
        return 4
    if "pitch" in t:
        return 5
    return 6


def rewrite_css_urls(css: str, dict_id: str) -> str:
    """Rewrite relative url() refs in dictionary CSS to the resource endpoint.

    Without this, a CSS served at /api/resource/{id}?name=x.css resolves its
    relative font/image urls against /api/resource/ -> malformed 422 requests.
    """
    def sub(m: re.Match) -> str:
        ref = m.group(2).strip()
        if ref.lower().startswith(("http:", "https:", "data:", "blob:", "/api/", "#", "//")):
            return m.group(0)
        return f"url(/api/resource/{dict_id}?name={quote(_resource_name(ref), safe='')})"

    css = _CSS_URL_RE.sub(sub, css)

    def import_sub(m: re.Match) -> str:
        ref = m.group(2).strip()
        if ref.lower().startswith(("http:", "https:", "data:", "blob:", "/api/", "#", "//")):
            return m.group(0)
        return (
            f'@import url("/api/resource/{dict_id}'
            f'?name={quote(_resource_name(ref), safe="")}")'
        )

    return re.sub(
        r"""@import\s+(?:url\(\s*)?(["'])([^"')]+)\1\s*\)?\s*;""",
        import_sub,
        css,
        flags=re.I,
    )


def _stylesheet_link(tag: str, dict_id: str) -> str | None:
    if not re.search(r"""\brel\s*=\s*["']?[^"'>]*stylesheet""", tag, re.I):
        return None
    m = re.search(r"""\bhref\s*=\s*(["'])(.*?)\1""", tag, re.I)
    if not m:
        return ""
    href = html_mod.unescape(m.group(2))
    if href.lower().startswith(("http:", "https:", "data:", "blob:", "/api/")):
        return tag
    return (
        f'<link rel="stylesheet" href="/api/resource/{dict_id}'
        f'?name={quote(_resource_name(href), safe="")}">'
    )


def rewrite_html(
    html: str,
    dict_id: str,
    css_name: str | None,
    css_names: list[str] | None = None,
) -> str:
    def sound_sub(m: re.Match) -> str:
        name = _resource_name(m.group(1))
        return f"/api/resource/{dict_id}?name={quote(name, safe='')}"

    def entry_sub(m: re.Match) -> str:
        raw = unquote(m.group(2)).split("#")[0]
        word = html_mod.unescape(raw)
        return (
            m.group(1) + "#" + m.group(3)
            + f' data-entry="{html_mod.escape(word, quote=True)}"'
        )

    has_stylesheet = False

    def link_sub(m: re.Match) -> str:
        nonlocal has_stylesheet
        tag = m.group(0)
        replaced = _stylesheet_link(tag, dict_id)
        if replaced is None:
            return ""  # non-stylesheet link tags are not useful inside srcdoc
        has_stylesheet = True
        return replaced

    def resource_url(name: str) -> str:
        return f"/api/resource/{dict_id}?name={quote(_resource_name(name), safe='')}"

    def src_sub(m: re.Match) -> str:
        return m.group(0)[: m.start(4) - m.start(0)] + resource_url(m.group(4)) + m.group(0)[
            m.end(4) - m.start(0):
        ]

    def srcset_sub(m: re.Match) -> str:
        parts = []
        for part in m.group(2).split(","):
            bits = part.strip().split(None, 1)
            if not bits:
                continue
            url = bits[0]
            if not url.startswith(("http:", "https:", "data:", "blob:", "/api/")):
                url = resource_url(url)
            parts.append(" ".join([url] + bits[1:]))
        return f'srcset="{", ".join(parts)}"'

    def style_urls(css: str) -> str:
        return rewrite_css_urls(css, dict_id)

    html = _SOUND_RE.sub(sound_sub, html)
    html = _ENTRY_RE.sub(entry_sub, html)
    html = _IMG_RE.sub(
        lambda m: m.group(1) + resource_url(m.group(2)) + m.group(3),
        html,
    )
    html = _SRC_RE.sub(src_sub, html)
    html = _POSTER_RE.sub(lambda m: f'poster="{resource_url(m.group(2))}"', html)
    html = _SRCSET_RE.sub(srcset_sub, html)
    html = _STYLE_ATTR_RE.sub(
        lambda m: f'style="{style_urls(m.group(2))}"', html
    )
    html = _STYLE_BLOCK_RE.sub(
        lambda m: m.group(1) + style_urls(m.group(2)) + m.group(3), html
    )
    html = _LINK_RE.sub(link_sub, html)
    names = [Path(n).name for n in (css_names or []) if n]
    if not has_stylesheet:
        if not names and css_name:
            names = [Path(css_name).name]
        links = "".join(
            f'<link rel="stylesheet" href="/api/resource/{dict_id}'
            f'?name={quote(name, safe="")}">'
            for name in dict.fromkeys(names)
        )
        html = links + html
    return html


class DictUpdate(BaseModel):
    tags: list[str] | None = None
    groups: list[str] | None = None
    enabled: bool | None = None
    allow_scripts: bool | None = None
    script_mode: str | None = None


class TagUpdate(BaseModel):
    label: str | None = None
    color: str | None = None
    bg: str | None = None
    order: int | None = None


class TagCreate(BaseModel):
    label: str
    color: str | None = None
    bg: str | None = None


class ScanRequest(BaseModel):
    path: str


class ImportRequest(BaseModel):
    folder: str | None = None
    ids: list[str] | None = None
    items: list[dict] | None = None
    conflict: str = "skip"
    allow_ignored: bool = False


class DeleteRequest(BaseModel):
    ids: list[str]
    cleanup_indexes: bool = False
    hard: bool = False


class IdsRequest(BaseModel):
    ids: list[str]


class BatchRequest(BaseModel):
    ids: list[str]
    enabled: bool


class PriorityRequest(BaseModel):
    ordered_ids: list[str]


class ConfigRequest(BaseModel):
    source_roots: list[str]


class SettingRequest(BaseModel):
    key: str
    value: Any


class PairRequest(BaseModel):
    token: str


class MigrateRequest(BaseModel):
    action: str = "dry-run"


class UnidicRequest(BaseModel):
    path: str
    backend: str | None = None


class ReadingBuildRequest(BaseModel):
    dict_id: str


class RepairRequest(BaseModel):
    ops: list[str]


class RepairJobRequest(BaseModel):
    ops: list[str]
    allow_large: bool = False


class IndexJobRequest(BaseModel):
    ids: list[str] | None = None


class ReadingJobRequest(BaseModel):
    ids: list[str] | None = None


class CorpusJobRequest(BaseModel):
    path: str
    source: str = ""


class ContentJobRequest(BaseModel):
    ids: list[str] | None = None


class ExportItem(BaseModel):
    dict_id: str
    key: str


class ExportRequest(BaseModel):
    items: list[ExportItem]
    include_audio: bool = False


def create_app(
    data_dir: str | Path | None = None,
    source_dirs: list[str] | None = None,
) -> FastAPI:
    data_dir = Path(data_dir) if data_dir else ROOT / "data"
    data_dir.mkdir(parents=True, exist_ok=True)
    index_dir = data_dir / "index"
    catalog_db = str(data_dir / "catalog.db")
    tag_config = str(data_dir / "tag_display.json")
    config_path = str(data_dir / "config.json")
    if source_dirs is None:
        source_dirs = config.get_config(config_path)["source_roots"]
    catalog.scan_catalog(source_dirs, catalog_db)

    def warm_readers():
        dictionaries = catalog.list_dictionaries(catalog_db)
        enabled = [d for d in dictionaries if d["enabled"]]
        # Size the LRU before warming: a 40-slot cache with >40 enabled
        # dictionaries evicts the readers it is about to warm, causing every
        # later lookup to rebuild all LazyMDict key lists (tens of seconds).
        lookup.ensure_reader_cache_capacity(len(enabled))
        for d in enabled:
            try:
                lookup.get_reader(d["mdx_path"])
            except Exception:
                pass

    threading.Thread(target=warm_readers, daemon=True).start()

    app = FastAPI(title="Touitsu")
    app.state.catalog_db = catalog_db
    app.state.index_dir = str(index_dir)
    app.state.source_dirs = source_dirs

    @app.middleware("http")
    async def revalidate_web_assets(request, call_next):
        # The web UI is edited in place while the server keeps running. Without
        # an explicit Cache-Control, browsers apply heuristic freshness and can
        # keep an old app.js next to a new index.html (or vice versa), which
        # leaves select-to-lookup and new settings silently missing. Make every
        # non-API response revalidate via its ETag/Last-Modified.
        response = await call_next(request)
        if not request.url.path.startswith("/api/") and response.status_code < 400:
            response.headers.setdefault("Cache-Control", "no-cache")
        return response

    net_cfg = config.get_config(config_path)["network"]
    network_mode = net_cfg["mode"]
    app.state.network_mode = network_mode
    app.state.pairing_token = (
        network.get_pairing_token(str(data_dir)) if network_mode == "lan" else None
    )
    app.state.sessions = network.SessionStore()
    app.state.pair_limiter = network.PairLimiter()
    app.state.jobs = jobs.JobManager()
    SESSION_COOKIE = "touitsu_session"

    def same_origin(request: Request) -> bool:
        origin = request.headers.get("origin") or request.headers.get("referer")
        if not origin:
            return True
        try:
            return urlsplit(origin).netloc.lower() == (
                request.headers.get("host") or ""
            ).lower()
        except ValueError:
            return False

    def session_valid(request: Request) -> bool:
        return app.state.sessions.valid(request.cookies.get(SESSION_COOKIE))

    def master_valid(request: Request) -> bool:
        token = request.headers.get("X-Touitsu-Token")
        master = app.state.pairing_token
        return bool(master and token and secrets.compare_digest(str(token), str(master)))

    def trusted_browser(request: Request) -> bool:
        return (
            network.is_local_host(request.client.host if request.client else None)
            or session_valid(request)
            or master_valid(request)
        )

    @app.middleware("http")
    async def guard_writes(request: Request, call_next):
        path = request.url.path
        method = request.method
        is_api = path.startswith("/api/")
        is_write = method in network.WRITE_METHODS
        client_host = request.client.host if request.client else None
        local = network.is_local_host(client_host)

        # CSRF/跨站写保护：Origin/Referer 存在时必须同源。
        if is_api and is_write and not same_origin(request):
            return JSONResponse({"detail": "跨站写请求已拒绝"}, status_code=403)

        # /api/pair 是唯一未认证可写例外（只创建会话）。
        if is_api and is_write and path != "/api/pair":
            if not local:
                if network_mode != "lan":
                    return JSONResponse({"detail": "非本机写请求已拒绝"}, status_code=403)
                if not (session_valid(request) or master_valid(request)):
                    return JSONResponse({"detail": "写操作需要配对会话"}, status_code=401)

        # 重 GET 防止恶意页面用 <img> 触发 CPU 扫描。
        heavy = (
            path.startswith("/api/repair/diagnose/")
            or path.startswith("/api/compat/")
            or path == "/api/lookup"
            or path == "/api/pitch"
        )
        if method == "GET" and is_api and heavy:
            if request.headers.get("sec-fetch-site", "").lower() == "cross-site":
                return JSONResponse({"detail": "跨站请求已拒绝"}, status_code=403)
        return await call_next(request)

    @app.get("/api/network")
    def api_network(request: Request):
        return {
            "mode": network_mode,
            "pairing_required": network_mode == "lan",
            "paired": session_valid(request),
            "lan_address": network.lan_address() if network_mode == "lan" else None,
            "mdns_name": net_cfg.get("mdns_name"),
        }

    @app.post("/api/pair")
    def api_pair(body: PairRequest, request: Request, response: Response):
        ip = request.client.host if request.client else "unknown"
        if network_mode != "lan":
            raise HTTPException(403, "当前网络模式不需要配对")
        if not app.state.pair_limiter.allowed(ip):
            raise HTTPException(429, "配对尝试过多，请稍后再试")
        master = app.state.pairing_token
        if not master or not secrets.compare_digest(str(body.token), str(master)):
            app.state.pair_limiter.failure(ip)
            raise HTTPException(401, "配对 token 不正确")
        app.state.pair_limiter.success(ip)
        sid, expires = app.state.sessions.create()
        response.set_cookie(
            SESSION_COOKIE,
            sid,
            max_age=network.SESSION_TTL_SECONDS,
            # Max-Age alone is enough for modern browsers, but some Edge
            # restart/session-restore paths only keep cookies that also carry
            # an explicit Expires attribute.
            expires=datetime.now(timezone.utc) + timedelta(
                seconds=network.SESSION_TTL_SECONDS
            ),
            httponly=True,
            samesite="strict",
            path="/",
        )
        return {"ok": True, "expires_at": expires}

    @app.get("/api/pair/status")
    def api_pair_status(request: Request):
        return {
            "paired": session_valid(request),
            "local": network.is_local_host(request.client.host if request.client else None),
            "mode": network_mode,
        }

    @app.post("/api/pair/logout")
    def api_pair_logout(request: Request, response: Response):
        app.state.sessions.revoke(request.cookies.get(SESSION_COOKIE))
        response.delete_cookie(SESSION_COOKIE, path="/")
        return {"ok": True}

    @app.get("/api/pair/token")
    def api_pair_token(request: Request):
        if not network.is_local_host(request.client.host if request.client else None):
            raise HTTPException(403, "主 token 仅限本机查看")
        return {"token": app.state.pairing_token}

    @app.post("/api/pair/rotate")
    def api_pair_rotate(request: Request):
        local = network.is_local_host(request.client.host if request.client else None)
        if not (local or master_valid(request)):
            raise HTTPException(403, "仅本机或主 token 可轮换")
        app.state.pairing_token = network.rotate_pairing_token(str(data_dir))
        app.state.sessions.clear()
        return {"token": app.state.pairing_token}

    def get_dicts() -> list[dict]:
        dictionaries = catalog.list_dictionaries(catalog_db)
        # Dictionaries can be enabled after startup; let the reader cache
        # follow the active set so it never falls back into LRU thrashing.
        enabled_count = sum(1 for d in dictionaries if d.get("enabled"))
        lookup.ensure_reader_cache_capacity(enabled_count)
        return dictionaries

    def find_dict(dict_id: str) -> dict:
        for d in get_dicts():
            if d["id"] == dict_id:
                return d
        raise HTTPException(404, f"unknown dictionary {dict_id}")

    @app.get("/api/dictionaries")
    def api_dictionaries():
        return get_dicts()

    @app.get("/api/tags")
    def api_tags():
        return tags.get_tag_display(tag_config)

    @app.post("/api/tags")
    def api_create_tag(body: TagCreate):
        try:
            return tags.create_tag(tag_config, body.label, body.color, body.bg)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.post("/api/tags/{internal}")
    def api_set_tag(internal: str, body: TagUpdate):
        try:
            return tags.set_tag_display_mapping(
                tag_config, internal, body.label, body.color, body.bg, body.order
            )
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.post("/api/dictionaries/batch")
    def api_batch(body: BatchRequest):
        return catalog.batch_toggle(catalog_db, body.ids, body.enabled)

    @app.get("/api/dictionaries/removed")
    def api_removed():
        return catalog.list_removed(catalog_db)

    @app.post("/api/dictionaries/delete")
    def api_delete(body: DeleteRequest):
        return catalog.delete_dictionaries(
            catalog_db, body.ids, str(index_dir), body.cleanup_indexes, body.hard
        )

    @app.post("/api/dictionaries/restore")
    def api_restore(body: IdsRequest):
        return catalog.restore_dictionaries(catalog_db, body.ids)

    @app.post("/api/dictionaries/allow-rediscover")
    def api_allow_rediscover(body: IdsRequest):
        return catalog.allow_rediscover(catalog_db, body.ids)

    @app.post("/api/dictionaries/{dict_id}")
    def api_update_dict(dict_id: str, body: DictUpdate):
        find_dict(dict_id)
        try:
            return catalog.update_dictionary(
                catalog_db, dict_id, body.tags, body.groups, body.enabled,
                body.allow_scripts, body.script_mode,
            )
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.post("/api/rescan")
    def api_rescan():
        return catalog.scan_catalog(app.state.source_dirs, catalog_db)

    @app.post("/api/scan")
    def api_scan(body: ScanRequest):
        try:
            return catalog.scan_folder(body.path, catalog_db)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.post("/api/import")
    def api_import(body: ImportRequest, request: Request):
        try:
            if body.folder:
                summary = catalog.import_from_folder(
                    catalog_db, body.folder, body.ids, body.conflict, body.allow_ignored
                )
            elif body.items is not None and network.is_local_host(
                request.client.host if request.client else None
            ):
                # Legacy local-only path; remote callers must use folder+ids
                # so the server re-scans and validates paths itself.
                summary = catalog.import_dictionaries(
                    catalog_db, body.items, body.conflict, body.allow_ignored
                )
            else:
                raise ValueError("缺少 folder；远程导入必须由服务端重新扫描")
        except ValueError as e:
            raise HTTPException(400, str(e))
        summary["dictionaries"] = get_dicts()
        return summary

    @app.post("/api/priority")
    def api_priority(body: PriorityRequest):
        try:
            return catalog.set_priority(catalog_db, body.ordered_ids)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/config")
    def api_get_config():
        return config.get_config(config_path)

    @app.post("/api/config")
    def api_set_config(body: ConfigRequest):
        warnings: list[str] = []
        try:
            cfg = config.set_config(
                config_path, body.source_roots, warnings_out=warnings
            )
        except ValueError as e:
            raise HTTPException(400, str(e))
        before_ids = {d["id"] for d in get_dicts()}
        app.state.source_dirs = cfg["source_roots"]
        rows = catalog.scan_catalog(app.state.source_dirs, catalog_db)
        added = [d for d in rows if d["id"] not in before_ids]
        return {
            **cfg,
            "warnings": warnings,
            "scanned": {
                "added": len(added),
                "total": len(rows),
                "names": [d["name"] for d in added[:20]],
            },
        }

    @app.get("/api/info/{dict_id}")
    def api_info(dict_id: str):
        d = find_dict(dict_id)
        return lookup.dictionary_info(d["mdx_path"])

    @app.post("/api/migrate")
    def api_migrate(body: MigrateRequest):
        try:
            if body.action == "dry-run":
                return migrate.plan(data_dir, app.state.source_dirs)
            if body.action == "apply":
                result = migrate.apply(data_dir, app.state.source_dirs)
                catalog.scan_catalog(app.state.source_dirs, catalog_db)
                return result
            if body.action == "rollback":
                result = migrate.rollback(data_dir)
                catalog.scan_catalog(app.state.source_dirs, catalog_db)
                return result
            raise ValueError("action 仅支持 dry-run/apply/rollback")
        except ValueError as e:
            raise HTTPException(400, str(e))

    def _index_info(d: dict) -> dict:
        if not d.get("mdx_path"):
            return {"dict_id": d["id"], "indexed": False, "path": None}
        new = index_path_for(d["mdx_path"], index_dir)
        legacy = legacy_index_path_for(d["mdx_path"], index_dir)
        path = new if new.exists() else (legacy if legacy.exists() else None)
        info = {
            "dict_id": d["id"],
            "indexed": path is not None,
            "path": str(path) if path else None,
            "legacy": bool(path and path == legacy),
            "schema_version": _index_schema_version(path) if path else 0,
            "reverse_ready": _index_has_reverse(path) if path else False,
        }
        if path:
            try:
                con = sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)
                try:
                    meta = dict(con.execute("SELECT k, v FROM meta"))
                    has_readings = con.execute(
                        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'"
                    ).fetchone()
                    readings_count = (
                        con.execute("SELECT COUNT(*) FROM readings").fetchone()[0]
                        if has_readings else 0
                    )
                finally:
                    con.close()
                info.update({
                    "entries": int(meta.get("num_entries", 0) or 0),
                    "readings": readings_count,
                    "stale": meta.get("source_path") not in (None, str(Path(d["mdx_path"]).resolve())),
                })
            except sqlite3.DatabaseError:
                info["error"] = "索引损坏"
        return info

    @app.get("/api/index/status")
    def api_index_status():
        return [_index_info(d) for d in get_dicts()]

    @app.get("/api/corpus/status")
    def api_corpus_status():
        return frequency.corpus_status(str(data_dir / "frequency.db"))

    @app.get("/api/content/status")
    def api_content_status():
        out = []
        for d in get_dicts():
            if not d.get("mdx_path"):
                out.append({"dict_id": d["id"], "indexed": False, "current": False})
                continue
            out.append({
                "dict_id": d["id"],
                "name": d["name"],
                **content.content_status(d["mdx_path"], str(index_dir)),
            })
        return out

    @app.get("/api/fs/roots")
    def api_fs_roots(request: Request):
        if not trusted_browser(request):
            raise HTTPException(403, "目录浏览需要本机或配对会话")
        return fsbrowse.roots()

    @app.get("/api/fs/list")
    def api_fs_list(path: str, request: Request):
        if not trusted_browser(request):
            raise HTTPException(403, "目录浏览需要本机或配对会话")
        try:
            return fsbrowse.list_dir(path)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/setup/status")
    def api_setup_status():
        unidic_path = config.resolve_unidic_path(config_path)
        unidic = Path(unidic_path)
        backends = tokenizer.available_backends()
        fugashi = backends["fugashi"]
        configured_backend = config.resolve_unidic_backend(config_path)
        available = [
            name for name in ("fugashi", "mecab") if backends.get(name)
        ]
        actual_backend = (
            configured_backend if configured_backend in available
            else (available[0] if available else None)
        )
        # "auto" is a preference, not a backend. The old comparison made
        # auto+fugashi look like a failed fallback and the settings pane said
        # "已选择 auto，当前不可用" while the backend was working.
        fallback_used = (
            bool(actual_backend)
            and configured_backend not in (None, "", "auto")
            and configured_backend not in available
        )
        dicts = get_dicts()
        indexes = [_index_info(d) for d in dicts]
        roots = []
        for root in app.state.source_dirs:
            roots.append(config.validate_root(root))
        freq_path = data_dir / "frequency.db"
        return {
            "python": sys.version.split()[0],
            "platform": platform.platform(),
            "dependencies": {
                "fugashi": fugashi,
                "mecab": backends["mecab"],
                "mdict_utils": True,
            },
            "unidic": {
                "path": unidic_path,
                "exists": unidic.is_dir(),
                "valid": (unidic / "sys.dic").exists() and (unidic / "dicrc").exists(),
                "fugashi": fugashi,
                "backend": actual_backend,
                "configured_backend": configured_backend,
                "fallback_used": fallback_used,
                "backend_version": tokenizer.backend_version(actual_backend),
                "mecab_version": tokenizer.mecab_version(),
            },
            "source_roots": roots,
            "dictionaries": {
                "total": len(dicts),
                "enabled": sum(1 for d in dicts if d["enabled"]),
                "available": sum(1 for d in dicts if d.get("available", True)),
                "indexed": sum(1 for i in indexes if i.get("indexed")),
                "readings": sum(1 for i in indexes if i.get("readings", 0) > 0),
            },
            "indexes": indexes,
            "frequency": {
                "built": freq_path.exists(),
                "size": freq_path.stat().st_size if freq_path.exists() else 0,
                "corpus": frequency.corpus_status(str(freq_path)),
            },
            "network": {
                "mode": network_mode,
                "lan_address": network.lan_address() if network_mode == "lan" else None,
            },
        }

    @app.post("/api/setup/unidic")
    def api_setup_unidic(body: UnidicRequest):
        path = Path(body.path).expanduser()
        if not path.is_dir():
            raise HTTPException(400, "UniDic 目录不存在")
        if not (path / "sys.dic").exists() or not (path / "dicrc").exists():
            raise HTTPException(400, "不是有效的 UniDic 目录（缺少 sys.dic/dicrc）")
        try:
            config.set_setting(config_path, "unidic.path", str(path.resolve()))
            if body.backend is not None:
                config.set_setting(config_path, "unidic.backend", body.backend)
        except ValueError as e:
            raise HTTPException(400, str(e))
        return {
            "ok": True,
            "path": str(path.resolve()),
            "backend": config.resolve_unidic_backend(config_path),
        }

    @app.post("/api/readings/build")
    def api_build_readings(body: ReadingBuildRequest, response: Response):
        response.headers.update(_DEPRECATION_HEADERS)
        d = find_dict(body.dict_id)
        cache_db = str(data_dir / "readings_cache.db")
        try:
            return readings.build_reading_index(
                d["mdx_path"], str(index_dir), cache_db=cache_db,
                unidic_dir=config.resolve_unidic_path(config_path),
                mecabrc_dir=str(data_dir),
                backend=config.resolve_unidic_backend(config_path),
            )
        except ImportError as e:
            raise HTTPException(400, "缺少 fugashi：请安装后重试（可选依赖）") from e
        except ValueError as e:
            raise HTTPException(400, str(e))

    def check_cancel(cancel):
        if cancel.is_set():
            raise jobs.JobCancelled()

    def start_job(kind: str, title: str, runner, resource: str | None = None):
        try:
            job_id = app.state.jobs.start(kind, title, runner, resource=resource)
        except RuntimeError as exc:
            raise HTTPException(409, str(exc))
        job = app.state.jobs.get(job_id) or {}
        return {"job_id": job_id, "queued": job.get("state") == "queued"}

    @app.post("/api/jobs/repair/diagnose/{dict_id}")
    def api_job_diagnose(dict_id: str):
        d = find_dict(dict_id)

        def runner(progress, cancel):
            return repair.diagnose_dictionary(
                d["mdx_path"],
                progress=lambda phase, done, total, percent: progress(
                    phase, done, total, percent
                ),
                cancel=lambda: check_cancel(cancel),
            )

        return start_job("repair-diagnose", f"诊断：{d['name']}", runner, resource="repair")

    @app.post("/api/jobs/repair/{dict_id}")
    def api_job_repair(dict_id: str, body: RepairJobRequest):
        d = find_dict(dict_id)

        def runner(progress, cancel):
            return repair.repair_dictionary(
                d["mdx_path"], body.ops, str(data_dir / "repair"),
                progress=lambda phase, done, total, percent: progress(
                    phase, done, total, percent
                ),
                cancel=lambda: check_cancel(cancel),
                allow_large=body.allow_large,
            )

        return start_job("repair", f"修复：{d['name']}", runner, resource="repair")

    @app.post("/api/jobs/index")
    def api_job_index(body: IndexJobRequest):
        selected = [
            d for d in get_dicts()
            if d.get("available", True) and (not body.ids or d["id"] in body.ids)
        ]

        def runner(progress, cancel):
            out = []
            for i, d in enumerate(selected):
                check_cancel(cancel)
                phase = f"索引：{d['name']}"
                progress(phase, 0, 1, 100.0 * i / max(1, len(selected)))
                from ..core.mdxio import ensure_key_index
                path = ensure_key_index(
                    d["mdx_path"], str(index_dir),
                    progress=lambda done, total: progress(
                        phase, done, total,
                        100.0 * (i + done / max(1, total)) / max(1, len(selected)),
                    ),
                    cancel=lambda: check_cancel(cancel),
                )
                out.append({"dict_id": d["id"], "path": str(path)})
            return {"indexed": out}

        return start_job("index", "建立词典索引", runner, resource="index")

    @app.post("/api/jobs/readings")
    def api_job_readings(body: ReadingJobRequest):
        selected = [
            d for d in get_dicts()
            if d.get("available", True) and (not body.ids or d["id"] in body.ids)
        ]

        def runner(progress, cancel):
            out = []
            cache_db = str(data_dir / "readings_cache.db")
            for i, d in enumerate(selected):
                check_cancel(cancel)
                phase = f"读音：{d['name']}"
                progress(phase, i, len(selected), 100.0 * i / max(1, len(selected)))
                try:
                    stats = readings.build_reading_index(
                        d["mdx_path"], str(index_dir), cache_db=cache_db,
                        unidic_dir=config.resolve_unidic_path(config_path),
                        mecabrc_dir=str(data_dir),
                        backend=config.resolve_unidic_backend(config_path),
                    )
                except ImportError as exc:
                    raise ValueError("缺少 fugashi：请安装后重试（可选依赖）") from exc
                out.append({"dict_id": d["id"], **stats})
            progress("完成", len(selected), len(selected), 100.0)
            return {"readings": out}

        return start_job("readings", "建立读音索引", runner, resource="readings")

    @app.post("/api/jobs/frequency")
    def api_job_frequency():
        def runner(progress, cancel):
            check_cancel(cancel)
            progress("重建收录度", 0, 1, 0.0)
            stats = frequency.build_frequency_index(
                str(index_dir), catalog_db, str(data_dir / "frequency.db")
            )
            progress("完成", 1, 1, 100.0)
            return stats

        return start_job("frequency", "重建收录度索引", runner, resource="frequency")

    @app.post("/api/jobs/frequency/import")
    def api_job_import_corpus(body: CorpusJobRequest):
        def runner(progress, cancel):
            check_cancel(cancel)
            progress("导入语料词频", 0, 1, 0.0)
            stats = frequency.import_corpus(
                body.path, str(data_dir / "frequency.db"), body.source
            )
            progress("完成", 1, 1, 100.0)
            return stats

        return start_job("frequency-corpus", "导入语料词频", runner, resource="frequency")

    @app.post("/api/jobs/content")
    def api_job_content(body: ContentJobRequest):
        selected = [
            d for d in get_dicts()
            if d.get("mdx_path")
            and d.get("available", True)
            and (not body.ids or d["id"] in body.ids)
        ]
        if not selected:
            raise HTTPException(400, "没有可建立正文索引的词典")

        def runner(progress, cancel):
            return content.rebuild_all_content(
                selected, str(index_dir),
                progress=progress,
                cancel=lambda: check_cancel(cancel),
            )

        return start_job("content", "建立正文索引", runner, resource="content")

    @app.post("/api/jobs/recommend")
    def api_job_recommend():
        def runner(progress, cancel):
            return recommend.build_pool(
                data_dir, index_dir, catalog_db,
                progress=progress,
                cancel=lambda: check_cancel(cancel),
                unidic_dir=config.resolve_unidic_path(config_path),
                mecabrc_dir=str(data_dir),
                backend=config.resolve_unidic_backend(config_path),
            )

        return start_job("recommend", "准备今日词单", runner, resource="recommend")

    def recommend_active_job():
        for job in app.state.jobs.list(active_only=True):
            if job.get("kind") == "recommend":
                return job
        return None

    @lru_cache(maxsize=64)
    def recommend_live(
        q: str, _signature: str, unidic_dir: str | None, backend: str
    ) -> dict:
        # ``_signature`` participates in the cache key so a dictionary/index
        # change does not serve a stale live row. The value itself is unused.
        return recommend.live_explore(
            data_dir,
            index_dir,
            catalog_db,
            q,
            unidic_dir=unidic_dir,
            mecabrc_dir=str(data_dir),
            backend=backend,
        )

    @app.get("/api/recommend/status")
    def api_recommend_status():
        sig = recommend.dict_signature(catalog_db, index_dir, data_dir)
        st = recommend.pool_status(recommend.db_path(data_dir), sig)
        job = recommend_active_job()
        st["building"] = bool(job)
        st["job"] = job
        return st

    @lru_cache(maxsize=2048)
    def recommend_morphemes(
        word: str, unidic_dir: str | None, mecabrc_dir: str, backend: str
    ) -> dict:
        return pitch.accent_data(
            word, unidic_dir=unidic_dir, mecabrc_dir=mecabrc_dir, backend=backend
        )

    def enrich_recommend_words(words: list[dict]) -> list[dict]:
        """Attach orthographic kana + accent parts to card words."""
        unidic_dir = config.resolve_unidic_path(config_path)
        backend = config.resolve_unidic_backend(config_path)
        for card in words or []:
            info = recommend_morphemes(
                card.get("word") or "",
                unidic_dir,
                str(data_dir),
                backend,
            )
            parts = []
            for m in info.get("morphemes") or []:
                kana = m.get("kana") or m.get("kana_base")
                if not kana:
                    continue
                parts.append({
                    "surface": m.get("surface"),
                    "kana": m.get("kana"),
                    "kana_base": m.get("kana_base"),
                    "pos1": m.get("pos1"),
                    "accent": m.get("accent"),
                    "nucleus": m.get("nucleus"),
                })
            if parts:
                card["morphemes"] = parts
                card["reading"] = "".join(
                    katakana_to_hiragana(
                        str(p.get("kana") or p.get("kana_base") or "")
                    ) for p in parts
                )
            else:
                card["morphemes"] = []
                card["reading"] = None
        return words

    def enrich_recommend_readings(data: dict) -> dict:
        """Attach orthographic kana + accent parts for today's visible cards.

        The stored pool reading is a pronunciation from the old readings
        index (ー for long vowels); cards must show the written kana instead.
        UniDic's ``kana``/``kanaBase`` is the source here; if UniDic is not
        available the card intentionally has no reading rather than a wrong
        pronunciation.
        """
        for cluster in data.get("clusters") or []:
            enrich_recommend_words(cluster.get("words") or [])
        return data

    @app.get("/api/recommend/today")
    def api_recommend_today(
        day: str = "",
        rotation: int = 0,
        familiar: str = "",
    ):
        database = recommend.db_path(data_dir)
        sig = recommend.dict_signature(catalog_db, index_dir, data_dir)
        st = recommend.pool_status(database, sig)
        job = recommend_active_job()
        st["building"] = bool(job)
        st["job"] = job
        if not st.get("ready"):
            return st
        try:
            data = recommend.select_today(
                database, day or None, rotation=rotation, familiar=familiar
            )
        except FileNotFoundError as exc:
            raise HTTPException(404, "今日词单尚未准备") from exc
        except ValueError as exc:
            raise HTTPException(400, str(exc)) from exc
        enrich_recommend_readings(data)
        data.update({
            "stale": st.get("stale", False),
            "seeds": st.get("seeds", 0),
            "relations": st.get("relations", 0),
            "building": bool(job),
            "job": job,
        })
        return data

    @app.get("/api/recommend/explore")
    def api_recommend_explore(
        type: str = "",
        q: str = "",
        offset: int = 0,
        limit: int = 12,
    ):
        database = recommend.db_path(data_dir)
        sig = recommend.dict_signature(catalog_db, index_dir, data_dir)
        st = recommend.pool_status(database, sig)
        job = recommend_active_job()
        st["building"] = bool(job)
        st["job"] = job
        if not st.get("ready"):
            return st
        offset = max(0, offset)
        limit = max(1, min(12, limit))
        try:
            data = recommend.explore(
                database, source_type=type, query=q, offset=offset, limit=limit
            )
        except FileNotFoundError as exc:
            raise HTTPException(404, "词群池尚未准备") from exc
        except ValueError as exc:
            raise HTTPException(400, str(exc)) from exc
        # The daily pool is a sample. When a word/reading is not in it, ask
        # the enabled thesaurus dictionaries directly so kana queries
        # (e.g. せつない → 切ない) still get a real word group.
        if (q.strip()
                and data.get("total", 0) == 0
                and (not type or type == "thesaurus")):
            try:
                live = recommend_live(
                    q,
                    sig,
                    config.resolve_unidic_path(config_path),
                    config.resolve_unidic_backend(config_path),
                )
            except Exception:
                live = {"rows": []}
            live_rows = copy.deepcopy(live.get("rows") or [])
            if live_rows:
                data["total"] = len(live_rows)
                data["rows"] = live_rows[offset:offset + limit]
                data["live"] = True
                types = dict(data.get("types") or {})
                types["thesaurus"] = max(
                    types.get("thesaurus", 0), len(live_rows)
                )
                data["types"] = types
                data["live"] = True
        for row in data.get("rows") or []:
            enrich_recommend_words(row.get("words") or [])
        data.update({
            "stale": st.get("stale", False),
            "seeds": st.get("seeds", 0),
            "relations": st.get("relations", 0),
            "building": bool(job),
            "job": job,
        })
        return data

    @app.get("/api/jobs")
    def api_jobs(active: int = 0):
        return app.state.jobs.list(active_only=bool(active))

    @app.get("/api/jobs/{job_id}")
    def api_job(job_id: str):
        job = app.state.jobs.get(job_id)
        if job is None:
            raise HTTPException(404, "任务不存在或已过期")
        return job

    @app.post("/api/jobs/{job_id}/cancel")
    def api_job_cancel(job_id: str):
        if not app.state.jobs.cancel(job_id):
            raise HTTPException(404, "任务不存在或已结束")
        return {"ok": True}

    @app.get("/api/repair/diagnose/{dict_id}")
    def api_diagnose(dict_id: str, response: Response):
        response.headers.update(_DEPRECATION_HEADERS)
        d = find_dict(dict_id)
        return repair.diagnose_dictionary(d["mdx_path"])

    @app.post("/api/frequency/build")
    def api_build_frequency(response: Response):
        response.headers.update(_DEPRECATION_HEADERS)
        return frequency.build_frequency_index(
            str(index_dir), catalog_db, str(data_dir / "frequency.db")
        )

    @app.get("/api/pitch")
    def api_pitch(q: str = Query(min_length=1)):
        return pitch.accent_data(
            q,
            unidic_dir=config.resolve_unidic_path(config_path),
            mecabrc_dir=str(data_dir),
            backend=config.resolve_unidic_backend(config_path),
        )

    @app.get("/api/compat/{dict_id}")
    def api_compat(dict_id: str):
        d = find_dict(dict_id)
        return compat.inspect_compatibility(d["mdx_path"])

    @app.post("/api/repair/{dict_id}")
    def api_repair(dict_id: str, body: RepairRequest, response: Response):
        response.headers.update(_DEPRECATION_HEADERS)
        d = find_dict(dict_id)
        try:
            return repair.repair_dictionary(
                d["mdx_path"], body.ops, str(data_dir / "repair")
            )
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/search/content")
    def api_search_content(
        q: str = Query(min_length=1),
        tags: str = "",
        tag_mode: str = "any",
        groups: str = "",
        dicts: str = "",
        limit: int = 5,
    ):
        """Definition-body search. Separate from smart headword lookup."""
        tag_filter = _csv_list(tags)
        group_filter = set(_csv_list(groups))
        id_filter = set(_csv_list(dicts))
        targets = [
            d
            for d in get_dicts()
            if d["enabled"]
            and d.get("available", True)
            and (not id_filter or d["id"] in id_filter)
            and catalog.tags_match(d["tags"], tag_filter, tag_mode)
            and (not group_filter or group_filter & set(d["groups"]))
        ]
        limit = max(1, min(int(limit), 20))
        missing, errors, results = [], [], []
        short_query = False
        for d in targets:
            try:
                hits = content.search_content(d["mdx_path"], str(index_dir), q, limit=limit)
            except content.ContentIndexMissing:
                missing.append({"dict_id": d["id"], "name": d["name"]})
                continue
            except Exception as exc:
                errors.append({"dict_id": d["id"], "name": d["name"], "message": str(exc)})
                continue
            short_query = short_query or bool(hits.get("short_query"))
            reader = lookup.get_reader(d["mdx_path"])
            css_name = Path(d["css_path"]).name if d["css_path"] else None
            for hit in hits.get("items", []):
                try:
                    parts = reader.get_html(hit["key"])
                except Exception:
                    continue
                if not parts:
                    continue
                raw_html = "<hr>".join(parts)
                results.append({
                    "dict_id": d["id"],
                    "dict_name": d["name"],
                    "tags": d["tags"],
                    "key": hit["key"],
                    "html": rewrite_html(raw_html, d["id"], css_name, d.get("css_paths")),
                    "snippet": html_to_snippet(raw_html),
                    "content_snippet": hit.get("snippet", ""),
                    "matched_via": None,
                })
        return {
            "query": q,
            "used_query": q,
            "mode": "content",
            "short_query": short_query,
            "tried": [q],
            "results": results,
            "missing_index": missing,
            "errors": errors,
        }

    @app.post("/api/export/anki")
    def api_export_anki(body: ExportRequest):
        try:
            result = export_core.anki_export(
                [item.model_dump() for item in body.items],
                get_dicts(),
                str(index_dir),
                include_audio=body.include_audio,
            )
        except ValueError as exc:
            raise HTTPException(400, str(exc))
        headers = {
            "Content-Disposition": f'attachment; filename="{result["filename"]}"',
            "X-Touitsu-Notes": str(result.get("notes", 0)),
            "X-Touitsu-Audio": str(result.get("audio", 0)),
        }
        return Response(
            content=result["content"],
            media_type=result["media_type"],
            headers=headers,
        )

    @app.get("/api/lookup")
    def api_lookup(
        q: str = Query(min_length=1),
        tags: str = "",
        tag_mode: str = "any",
        groups: str = "",
        dicts: str = "",
        use_deinflect: bool = True,
        mode: str = "full",
        trim: bool = False,
    ):
        if mode not in ("full", "prefix", "suffix"):
            raise HTTPException(400, "mode 仅支持 full/prefix/suffix")
        # tag_mode is accepted for old clients but always union semantics.
        tag_filter = _csv_list(tags)
        group_filter = set(_csv_list(groups))
        id_filter = set(_csv_list(dicts))
        targets = [
            d
            for d in get_dicts()
            if d["enabled"]
            and d.get("available", True)
            and (not id_filter or d["id"] in id_filter)
            and catalog.tags_match(d["tags"], tag_filter, tag_mode)
            and (not group_filter or group_filter & set(d["groups"]))
        ]
        cfg = config.get_config(config_path)
        use_lemma = mode == "full" and bool(cfg.get("search", {}).get("unidic_lemma"))
        corpus_sort = bool(cfg.get("ranking", {}).get("frequency", {}).get("corpus_sort"))
        corpus = (
            frequency.corpus_map(str(data_dir / "frequency.db")) if corpus_sort else {}
        )

        def candidates_for(query):
            cands = deinflect(query)[1:] if (mode == "full" and use_deinflect) else []
            if use_lemma:
                for lemma in readings.lemmas_for(
                    query,
                    unidic_dir=config.resolve_unidic_path(config_path),
                    mecabrc_dir=str(data_dir),
                    backend=config.resolve_unidic_backend(config_path),
                ):
                    if all(c["word"] != lemma for c in cands):
                        cands.append({"word": lemma, "trace": ["UniDic 词形还原"]})
            return cands

        def run_one(query):
            results, errors = [], []
            tried = [query]
            candidates = candidates_for(query)
            for d in targets:
                css_name = Path(d["css_path"]).name if d["css_path"] else None
                matched_via = None
                try:
                    if mode in ("prefix", "suffix"):
                        hits = lookup.lookup_by_mode(
                            d["mdx_path"], query, str(index_dir), mode, limit=20
                        )
                    else:
                        hits = lookup.lookup_exact(d["mdx_path"], query, str(index_dir))
                        if not hits:
                            for cand in candidates:
                                hits = lookup.lookup_exact(
                                    d["mdx_path"], cand["word"], str(index_dir)
                                )
                                if hits:
                                    matched_via = cand
                                    if cand["word"] not in tried:
                                        tried.append(cand["word"])
                                    break
                except Exception as exc:  # isolate one broken dictionary
                    errors.append(
                        {"dict_id": d["id"], "name": d["name"], "message": str(exc)}
                    )
                    continue
                for h in hits:
                    results.append(
                        {
                            "dict_id": d["id"],
                            "dict_name": d["name"],
                            "tags": d["tags"],
                            "key": h["key"],
                            "html": rewrite_html(
                                h["html"], d["id"], css_name, d.get("css_paths")
                            ),
                            "snippet": html_to_snippet(h["html"]),
                            "matched_via": matched_via,
                        }
                    )
            if corpus_sort:
                results = frequency.rank_by_corpus(
                    results, corpus, lambda r: r["key"]
                )
            return results, errors, tried

        attempts = [q]
        token_source = None
        if trim:
            tokens, used_unidic = readings.short_units(
                q,
                unidic_dir=config.resolve_unidic_path(config_path),
                mecabrc_dir=str(data_dir),
                backend=config.resolve_unidic_backend(config_path),
            )
            token_source = "unidic" if used_unidic else "fallback"
            attempts = trim_candidates(q, tokens)
        results, errors, tried = [], [], [q]
        used_query = q
        for attempt in attempts:
            results, errors, tried = run_one(attempt)
            if results:
                used_query = attempt
                break
        return {
            "query": q,
            "used_query": used_query,
            "trimmed_from": q if used_query != q else None,
            "trim_attempts": attempts if trim else [],
            "token_source": token_source,
            "tried": tried,
            "results": results,
            "errors": errors,
        }

    @app.get("/api/peek")
    def api_peek(
        q: str = Query(min_length=1),
        tags: str = "",
        tag_mode: str = "any",
        groups: str = "",
        dicts: str = "",
        limit: int = 220,
    ):
        """One-lightweight-result preview for the selection token ribbon.

        Returns plain text only (never dictionary HTML) so the parent page can
        render a single Peek card without a sandboxed frame. It respects the
        same scope filters as /api/lookup and picks the first enabled
        dictionary in priority order.
        """
        tag_filter = _csv_list(tags)
        group_filter = set(_csv_list(groups))
        id_filter = set(_csv_list(dicts))
        limit = max(80, min(int(limit), 400))
        results = []
        for d in get_dicts():
            if not (
                d["enabled"]
                and d.get("available", True)
                and (not id_filter or d["id"] in id_filter)
                and catalog.tags_match(d["tags"], tag_filter, tag_mode)
                and (not group_filter or group_filter & set(d["groups"]))
            ):
                continue
            try:
                hits = lookup.lookup_exact(d["mdx_path"], q, str(index_dir))
            except Exception:
                continue
            if not hits:
                continue
            h = hits[0]
            results.append({
                "key": h["key"],
                "dict_id": d["id"],
                "dict_name": d["name"],
                "tags": d["tags"],
                "snippet": html_to_snippet(h["html"], limit=limit),
            })
            if len(results) >= 30:
                break
        if not results:
            return {"query": q, "found": False, "snippet": "", "results": []}
        default = min(results, key=lambda r: peek_rank(r["tags"]))
        return {
            "query": q,
            "found": True,
            "key": default["key"],
            "dict_id": default["dict_id"],
            "dict_name": default["dict_name"],
            "tags": default["tags"],
            "snippet": default["snippet"],
            "default_dict_id": default["dict_id"],
            "results": results,
        }

    @app.get("/api/suggest")
    def api_suggest(
        q: str = Query(min_length=1),
        limit: int = 20,
        tags: str = "",
        tag_mode: str = "any",
        groups: str = "",
        dicts: str = "",
    ):
        """Accurate/complete candidates: exact, reading, deinflect, prefix.

        Coverage is NOT computed here (async reference only), so the hot path
        stays independent of frequency.db.
        """
        limit = max(1, min(int(limit), 50))
        q_norm = norm_key(q)
        tag_filter = _csv_list(tags)
        group_filter = set(_csv_list(groups))
        id_filter = set(_csv_list(dicts))
        targets = [
            d for d in get_dicts()
            if d["enabled"] and d.get("available", True)
            and (not id_filter or d["id"] in id_filter)
            and catalog.tags_match(d["tags"], tag_filter, tag_mode)
            and (not group_filter or group_filter & set(d["groups"]))
        ]
        ranks = {"exact": 0, "reading": 1, "deinflect": 2, "prefix": 3}
        best: dict[str, dict] = {}
        errors = []

        def add(key, kind, d, trace=None, deinflect_rank=None):
            if not key:
                return
            item = best.get(key)
            if item is None:
                best[key] = {
                    "key": key, "kind": kind, "trace": trace,
                    "dict_name": d["name"], "dict_ids": {d["id"]},
                    "priority": d.get("priority", 0),
                    "deinflect_rank": deinflect_rank,
                }
                return
            item["dict_ids"].add(d["id"])
            if kind == "deinflect" and item["kind"] == "deinflect":
                if deinflect_rank is not None:
                    item["deinflect_rank"] = min(
                        item.get("deinflect_rank", 10**6), deinflect_rank
                    )
            if ranks[kind] < ranks[item["kind"]]:
                item["kind"] = kind
                item["trace"] = trace
                item["dict_name"] = d["name"]
                item["deinflect_rank"] = deinflect_rank

        # All deinflect candidates are resolved in one indexed query per
        # dictionary. The previous [1:6] slice missed correct forms such as
        # 食べる for 食べさせられなかった (it sorted to position 12).
        candidates = deinflect(q)[1:] if len(q_norm) >= 2 else []
        cfg = config.get_config(config_path)
        if cfg.get("search", {}).get("unidic_lemma"):
            for lemma in readings.lemmas_for(
                q,
                unidic_dir=config.resolve_unidic_path(config_path),
                mecabrc_dir=str(data_dir),
                backend=config.resolve_unidic_backend(config_path),
            ):
                if all(c["word"] != lemma for c in candidates):
                    candidates.append({"word": lemma, "trace": ["UniDic 词形还原"]})
        candidate_by_norm = {}
        for rank, cand in enumerate(candidates):
            candidate_by_norm.setdefault(norm_key(cand["word"]), (rank, cand))
        for d in targets:
            try:
                db = ensure_key_index(d["mdx_path"], str(index_dir))
                for key in lookup.exact_keys(d["mdx_path"], q, str(index_dir), 8):
                    add(key, "exact", d)
                for key in readings.reading_matches(db, q_norm):
                    add(key, "reading", d)
                for key in readings.reading_prefix_matches(db, q_norm, 6):
                    add(key, "reading", d)
                if candidates:
                    for key in lookup.exact_keys_many(
                        d["mdx_path"],
                        [c["word"] for c in candidates],
                        str(index_dir),
                        limit=max(200, len(candidates) * 8),
                    ):
                        match = candidate_by_norm.get(norm_key(key))
                        if match:
                            rank, cand = match
                            add(key, "deinflect", d, cand["trace"], rank)
                for key in lookup.lookup_prefix(d["mdx_path"], q, str(index_dir), 8):
                    add(key, "prefix", d)
            except Exception as exc:
                errors.append({"dict_id": d["id"], "name": d["name"], "message": str(exc)})
        corpus_sort = bool(cfg.get("ranking", {}).get("frequency", {}).get("corpus_sort"))
        corpus = (
            frequency.corpus_map(str(data_dir / "frequency.db")) if corpus_sort else {}
        )

        def item_key(item):
            hit = corpus.get(norm_key(item["key"])) if corpus_sort else None
            kind_rank = ranks[item["kind"]]
            if item["kind"] == "deinflect":
                # A lemma found in more enabled dictionaries is the safer
                # reading of an ambiguous surface (食べます → 食べる, not
                # 食ぶ). Deinflect order is the tie-breaker when coverage is
                # equal, so the standard chain still wins.
                coverage = -len(item["dict_ids"])
                chain = item.get("deinflect_rank", 10**6)
                if corpus_sort:
                    return (
                        kind_rank, coverage, chain,
                        0 if hit else 1,
                        int(hit.get("rank") or 10**9) if hit else 10**9,
                        -int(hit.get("count") or 0) if hit else 0,
                        len(item["key"]), item["priority"], item["key"],
                    )
                return (
                    kind_rank, coverage, chain,
                    len(item["key"]), item["priority"], item["key"],
                )
            if corpus_sort:
                return (
                    kind_rank,
                    0 if hit else 1,
                    int(hit.get("rank") or 10**9) if hit else 10**9,
                    -int(hit.get("count") or 0) if hit else 0,
                    len(item["key"]), item["priority"], item["key"],
                )
            return (kind_rank, len(item["key"]), item["priority"], item["key"])

        items = sorted(best.values(), key=item_key)[:limit]
        for item in items:
            item["dict_count"] = len(item.pop("dict_ids"))
            item.pop("deinflect_rank", None)
            hit = corpus.get(norm_key(item["key"])) if corpus_sort else None
            item["corpus_count"] = int(hit.get("count") or 0) if hit else 0
            item["corpus_rank"] = hit.get("rank") if hit else None
        return {
            "query": q,
            "items": items,
            "total_enabled": len(targets),
            "errors": errors,
        }

    @app.get("/api/ranking/frequency")
    def api_ranking_frequency(
        q: str = "",
        words: str = "",
        limit: int = 20,
    ):
        # Idle async reference: per-word PK lookups, never orders candidates.
        cfg = config.get_config(config_path)
        corpus = frequency.corpus_status(str(data_dir / "frequency.db"))
        if not cfg["ranking"]["frequency"]["enabled"]:
            return {
                "enabled": False, "built": False, "items": [],
                "total_enabled": 0, "corpus": corpus,
            }
        word_list = [w for w in (words.split("\n") if words else []) if w.strip()]
        if not word_list:
            if not q:
                raise HTTPException(400, "需要 q 或 words")
            suggested = api_suggest(q=q, limit=min(limit, 50))
            word_list = [item["key"] for item in suggested["items"]]
        items = frequency.frequency_reference(
            word_list, str(data_dir / "frequency.db"), str(index_dir), catalog_db
        )
        enabled = [d for d in get_dicts() if d["enabled"] and d.get("available", True)]
        return {
            "enabled": True,
            "built": (data_dir / "frequency.db").exists(),
            "items": items,
            "total_enabled": len(enabled),
            "corpus": corpus,
            "corpus_sort": bool(cfg["ranking"]["frequency"].get("corpus_sort")),
        }

    @app.post("/api/config/setting")
    def api_set_setting(body: SettingRequest):
        try:
            return config.set_setting(config_path, body.key, body.value)
        except ValueError as e:
            raise HTTPException(400, str(e))

    def resource_headers(filename: str, ctype: str) -> dict:
        headers = {
            "Cache-Control": "public, max-age=86400",
            "X-Content-Type-Options": "nosniff",
            "Access-Control-Allow-Origin": "*",
            "Cross-Origin-Resource-Policy": "cross-origin",
        }
        if Path(filename).suffix.lower() in _ACTIVE_IMAGE_EXTS:
            headers["Content-Security-Policy"] = (
                "sandbox; default-src 'none'; style-src 'unsafe-inline'"
            )
        return headers

    def safe_resource_name(raw: str) -> str:
        name = unquote(raw or "").replace("\\", "/").lstrip("/")
        parts = [p for p in name.split("/") if p not in ("", ".", "..")]
        if not parts:
            raise HTTPException(404, "resource not found")
        safe = "/".join(parts)
        ext = Path(safe).suffix.lower()
        if ext in _BLOCKED_RESOURCE_EXTS or any(p.startswith(".") for p in parts):
            raise HTTPException(404, f"resource not found: {raw}")
        return safe

    @app.get("/api/resource/{dict_id}")
    def api_resource(dict_id: str, name: str):
        d = find_dict(dict_id)
        safe_name = safe_resource_name(name)
        ext = Path(safe_name).suffix.lower()
        # External CSS files are served from the dictionary folder, not only
        # the same-stem css_path, because real dictionaries use arbitrary names.
        if ext == ".css":
            base = Path(d["dir"]).resolve()
            target = (base / safe_name).resolve()
            if target.is_relative_to(base) and target.is_file():
                css = target.read_text(encoding="utf-8", errors="ignore")
                return Response(
                    content=rewrite_css_urls(css, dict_id),
                    media_type="text/css",
                    headers=resource_headers(safe_name, "text/css"),
                )
        mdd_paths = d.get("mdd_paths") or ([d["mdd_path"]] if d.get("mdd_path") else [])
        for mdd_path in mdd_paths:
            data = lookup.get_resource(mdd_path, safe_name)
            if data is not None:
                ctype = mimetypes.guess_type(safe_name)[0] or "application/octet-stream"
                if ext == ".css":
                    css = data.decode("utf-8", errors="ignore")
                    data = rewrite_css_urls(css, dict_id).encode("utf-8")
                    ctype = "text/css"
                return Response(
                    content=data,
                    media_type=ctype,
                    headers=resource_headers(safe_name, ctype),
                )
        base = Path(d["dir"]).resolve()
        target = (base / safe_name).resolve()
        if target.is_relative_to(base) and target.is_file():
            ctype = mimetypes.guess_type(safe_name)[0] or "application/octet-stream"
            if ext == ".css":
                css = target.read_text(encoding="utf-8", errors="ignore")
                return Response(
                    content=rewrite_css_urls(css, dict_id),
                    media_type="text/css",
                    headers=resource_headers(safe_name, "text/css"),
                )
            return FileResponse(
                target,
                media_type=ctype,
                headers=resource_headers(safe_name, ctype),
            )
        raise HTTPException(404, f"resource not found: {name}")

    web_dir = ROOT / "web"
    if web_dir.is_dir():
        app.mount("/", StaticFiles(directory=web_dir, html=True), name="web")
    return app
