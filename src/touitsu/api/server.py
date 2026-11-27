from __future__ import annotations

import html as html_mod
import mimetypes
import re
import threading
from pathlib import Path
from typing import Any
from urllib.parse import quote, unquote

from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from ..core import catalog, compat, config, frequency, lookup, network, pitch, readings, repair, tags
from ..core.japanese import deinflect

ROOT = Path(__file__).resolve().parents[3]

_SOUND_RE = re.compile(r"""sound://([^"'\s>]+)""")
_ENTRY_RE = re.compile(r"""(href=["'])entry://([^"']+)(["'])""", re.I)
_IMG_RE = re.compile(r"""(<img\b[^>]*?\bsrc=["'])(?!https?:|data:|/api/)([^"']+)(["'])""", re.I)
_LINK_RE = re.compile(r"<link\b[^>]*>", re.I)
_CSS_URL_RE = re.compile(r"""url\(\s*(['"]?)([^'")]+)\1\s*\)""", re.I)


def rewrite_css_urls(css: str, dict_id: str) -> str:
    """Rewrite relative url() refs in dictionary CSS to the resource endpoint.

    Without this, a CSS served at /api/resource/{id}?name=x.css resolves its
    relative font/image urls against /api/resource/ -> malformed 422 requests.
    """
    def sub(m: re.Match) -> str:
        ref = m.group(2).strip()
        if ref.startswith(("http:", "https:", "data:", "/api/", "#")):
            return m.group(0)
        return f"url(/api/resource/{dict_id}?name={quote(ref, safe='')})"
    return _CSS_URL_RE.sub(sub, css)


def rewrite_html(html: str, dict_id: str, css_name: str | None) -> str:
    def sound_sub(m: re.Match) -> str:
        name = unquote(m.group(1))
        return f"/api/resource/{dict_id}?name={quote(name, safe='')}"

    def entry_sub(m: re.Match) -> str:
        raw = unquote(m.group(2)).split("#")[0]
        word = html_mod.unescape(raw)
        return (
            m.group(1) + "#" + m.group(3)
            + f' data-entry="{html_mod.escape(word, quote=True)}"'
        )

    html = _SOUND_RE.sub(sound_sub, html)
    html = _ENTRY_RE.sub(entry_sub, html)
    html = _IMG_RE.sub(
        lambda m: m.group(1)
        + f"/api/resource/{dict_id}?name={quote(unquote(m.group(2)), safe='')}"
        + m.group(3),
        html,
    )
    html = _LINK_RE.sub("", html)
    if css_name:
        html = (
            f'<link rel="stylesheet" href="/api/resource/{dict_id}'
            f'?name={quote(css_name, safe="")}">' + html
        )
    return html


class DictUpdate(BaseModel):
    tags: list[str] | None = None
    groups: list[str] | None = None
    enabled: bool | None = None


class TagUpdate(BaseModel):
    label: str | None = None
    color: str | None = None
    bg: str | None = None
    order: int | None = None


class ScanRequest(BaseModel):
    path: str


class ImportRequest(BaseModel):
    items: list[dict]
    conflict: str = "skip"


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


class ReadingBuildRequest(BaseModel):
    dict_id: str


class RepairRequest(BaseModel):
    ops: list[str]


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
        for d in catalog.list_dictionaries(catalog_db):
            if d["enabled"]:
                try:
                    lookup.get_reader(d["mdx_path"])
                except Exception:
                    pass

    threading.Thread(target=warm_readers, daemon=True).start()

    app = FastAPI(title="Touitsu")
    app.state.catalog_db = catalog_db
    app.state.index_dir = str(index_dir)
    app.state.source_dirs = source_dirs

    net_cfg = config.get_config(config_path)["network"]
    network_mode = net_cfg["mode"]
    pairing_token = network.get_pairing_token(str(data_dir)) if network_mode == "lan" else None
    app.state.network_mode = network_mode

    @app.middleware("http")
    async def guard_writes(request: Request, call_next):
        if network_mode == "lan" and request.method in network.WRITE_METHODS:
            client_host = request.client.host if request.client else None
            if not network.is_local_host(client_host) and network.is_write_path(request.url.path):
                if request.headers.get("X-Touitsu-Token") != pairing_token:
                    return JSONResponse({"detail": "写操作需要配对 token"}, status_code=401)
        return await call_next(request)

    @app.get("/api/network")
    def api_network():
        return {
            "mode": network_mode,
            "pairing_required": network_mode == "lan",
            "lan_address": network.lan_address() if network_mode == "lan" else None,
            "mdns_name": net_cfg.get("mdns_name"),
        }

    def get_dicts() -> list[dict]:
        return catalog.list_dictionaries(catalog_db)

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

    @app.post("/api/dictionaries/{dict_id}")
    def api_update_dict(dict_id: str, body: DictUpdate):
        find_dict(dict_id)
        return catalog.update_dictionary(
            catalog_db, dict_id, body.tags, body.groups, body.enabled
        )

    @app.post("/api/rescan")
    def api_rescan():
        return catalog.scan_catalog(source_dirs, catalog_db)

    @app.post("/api/scan")
    def api_scan(body: ScanRequest):
        try:
            return catalog.scan_folder(body.path, catalog_db)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.post("/api/import")
    def api_import(body: ImportRequest):
        summary = catalog.import_dictionaries(catalog_db, body.items, body.conflict)
        summary["dictionaries"] = get_dicts()
        return summary

    @app.post("/api/priority")
    def api_priority(body: PriorityRequest):
        return catalog.set_priority(catalog_db, body.ordered_ids)

    @app.get("/api/config")
    def api_get_config():
        return config.get_config(config_path)

    @app.post("/api/config")
    def api_set_config(body: ConfigRequest):
        try:
            return config.set_config(config_path, body.source_roots)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/info/{dict_id}")
    def api_info(dict_id: str):
        d = find_dict(dict_id)
        return lookup.dictionary_info(d["mdx_path"])

    @app.post("/api/readings/build")
    def api_build_readings(body: ReadingBuildRequest):
        d = find_dict(body.dict_id)
        cache_db = str(data_dir / "readings_cache.db")
        try:
            return readings.build_reading_index(
                d["mdx_path"], str(index_dir), cache_db=cache_db
            )
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/repair/diagnose/{dict_id}")
    def api_diagnose(dict_id: str):
        d = find_dict(dict_id)
        return repair.diagnose_dictionary(d["mdx_path"])

    @app.post("/api/frequency/build")
    def api_build_frequency():
        return frequency.build_frequency_index(
            str(index_dir), catalog_db, str(data_dir / "frequency.db")
        )

    @app.get("/api/pitch")
    def api_pitch(q: str = Query(min_length=1)):
        return pitch.accent_data(q)

    @app.get("/api/compat/{dict_id}")
    def api_compat(dict_id: str):
        d = find_dict(dict_id)
        return compat.inspect_compatibility(d["mdx_path"])

    @app.post("/api/repair/{dict_id}")
    def api_repair(dict_id: str, body: RepairRequest):
        d = find_dict(dict_id)
        try:
            return repair.repair_dictionary(
                d["mdx_path"], body.ops, str(data_dir / "repair")
            )
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/lookup")
    def api_lookup(
        q: str = Query(min_length=1),
        tags: str = "",
        tag_mode: str = "any",
        groups: str = "",
        dicts: str = "",
        use_deinflect: bool = True,
        mode: str = "full",
    ):
        tag_filter = list(filter(None, tags.split(",")))
        group_filter = set(filter(None, groups.split(",")))
        id_filter = set(filter(None, dicts.split(",")))
        targets = [
            d
            for d in get_dicts()
            if d["enabled"]
            and (not id_filter or d["id"] in id_filter)
            and catalog.tags_match(d["tags"], tag_filter, tag_mode)
            and (not group_filter or group_filter & set(d["groups"]))
        ]
        results = []
        tried = [q]
        for d in targets:
            css_name = Path(d["css_path"]).name if d["css_path"] else None
            matched_via = None
            if mode in ("prefix", "suffix"):
                hits = lookup.lookup_by_mode(d["mdx_path"], q, str(index_dir), mode)
            else:
                hits = lookup.lookup_exact(d["mdx_path"], q, str(index_dir))
                if not hits and use_deinflect:
                    for cand in deinflect(q)[1:]:
                        hits = lookup.lookup_exact(
                            d["mdx_path"], cand["word"], str(index_dir)
                        )
                        if hits:
                            matched_via = cand
                            if cand["word"] not in tried:
                                tried.append(cand["word"])
                            break
            for h in hits:
                results.append(
                    {
                        "dict_id": d["id"],
                        "dict_name": d["name"],
                        "tags": d["tags"],
                        "key": h["key"],
                        "html": rewrite_html(h["html"], d["id"], css_name),
                        "matched_via": matched_via,
                    }
                )
        return {"query": q, "tried": tried, "results": results}

    @app.get("/api/suggest")
    def api_suggest(q: str = Query(min_length=1), limit: int = 12):
        # Hot path: prefix candidates only. NO synchronous frequency counting
        # (ranking.frequency.enabled defaults off; frequency is async reference).
        out = []
        seen = set()
        cap = max(limit * 2, 24)
        for d in get_dicts():
            if not d["enabled"]:
                continue
            for key in lookup.lookup_prefix(d["mdx_path"], q, str(index_dir), cap):
                if key not in seen:
                    seen.add(key)
                    out.append({"key": key, "dict_name": d["name"]})
                    if len(out) >= limit:
                        return out
        return out

    @app.get("/api/ranking/frequency")
    def api_ranking_frequency(q: str = Query(min_length=1), limit: int = 12):
        # Idle async reference: per-word PK lookups, never orders candidates.
        cfg = config.get_config(config_path)
        if not cfg["ranking"]["frequency"]["enabled"]:
            return {"enabled": False, "items": []}
        words = [r["key"] for r in api_suggest(q, limit)]
        items = frequency.frequency_reference(
            words, str(data_dir / "frequency.db"), str(index_dir), catalog_db
        )
        return {"enabled": True, "items": items}

    @app.post("/api/config/setting")
    def api_set_setting(body: SettingRequest):
        try:
            return config.set_setting(config_path, body.key, body.value)
        except ValueError as e:
            raise HTTPException(400, str(e))

    @app.get("/api/resource/{dict_id}")
    def api_resource(dict_id: str, name: str):
        d = find_dict(dict_id)
        if d["css_path"] and name == Path(d["css_path"]).name:
            css = Path(d["css_path"]).read_text(encoding="utf-8", errors="ignore")
            return Response(
                content=rewrite_css_urls(css, dict_id),
                media_type="text/css",
                headers={"Cache-Control": "public, max-age=86400"},
            )
        if d["mdd_path"]:
            data = lookup.get_resource(d["mdd_path"], name)
            if data is not None:
                ctype = mimetypes.guess_type(name)[0] or "application/octet-stream"
                return Response(
                    content=data,
                    media_type=ctype,
                    headers={"Cache-Control": "public, max-age=86400"},
                )
        base = Path(d["dir"]).resolve()
        target = (base / name).resolve()
        if str(target).startswith(str(base)) and target.is_file():
            return FileResponse(
                target,
                media_type=mimetypes.guess_type(name)[0] or "application/octet-stream",
            )
        raise HTTPException(404, f"resource not found: {name}")

    web_dir = ROOT / "web"
    if web_dir.is_dir():
        app.mount("/", StaticFiles(directory=web_dir, html=True), name="web")
    return app


app = create_app()