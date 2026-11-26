from __future__ import annotations

import html as html_mod
import mimetypes
import re
import threading
from pathlib import Path
from urllib.parse import quote, unquote

from fastapi import FastAPI, HTTPException, Query
from fastapi.responses import FileResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from ..core import catalog, lookup, tags
from ..core.japanese import deinflect

ROOT = Path(__file__).resolve().parents[3]

_SOUND_RE = re.compile(r"""sound://([^"'\s>]+)""")
_ENTRY_RE = re.compile(r"""(href=["'])entry://([^"']+)(["'])""", re.I)
_IMG_RE = re.compile(r"""(<img\b[^>]*?\bsrc=["'])(?!https?:|data:|/api/)([^"']+)(["'])""", re.I)
_LINK_RE = re.compile(r"<link\b[^>]*>", re.I)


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


def create_app(
    data_dir: str | Path | None = None,
    source_dirs: list[str] | None = None,
) -> FastAPI:
    data_dir = Path(data_dir) if data_dir else ROOT / "data"
    data_dir.mkdir(parents=True, exist_ok=True)
    index_dir = data_dir / "index"
    catalog_db = str(data_dir / "catalog.db")
    tag_config = str(data_dir / "tag_display.json")
    if source_dirs is None:
        source_dirs = [str(ROOT.parent / "mdicts"), str(ROOT.parent / "mdict2")]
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

    @app.post("/api/dictionaries/{dict_id}")
    def api_update_dict(dict_id: str, body: DictUpdate):
        find_dict(dict_id)
        return catalog.update_dictionary(
            catalog_db, dict_id, body.tags, body.groups, body.enabled
        )

    @app.post("/api/rescan")
    def api_rescan():
        return catalog.scan_catalog(source_dirs, catalog_db)

    @app.get("/api/info/{dict_id}")
    def api_info(dict_id: str):
        d = find_dict(dict_id)
        return lookup.dictionary_info(d["mdx_path"])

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
        out = []
        seen = set()
        for d in get_dicts():
            if not d["enabled"]:
                continue
            for key in lookup.lookup_prefix(d["mdx_path"], q, str(index_dir), limit):
                if key not in seen:
                    seen.add(key)
                    out.append({"key": key, "dict_name": d["name"]})
                if len(out) >= limit:
                    return out
        return out

    @app.get("/api/resource/{dict_id}")
    def api_resource(dict_id: str, name: str):
        d = find_dict(dict_id)
        if d["css_path"] and name == Path(d["css_path"]).name:
            return FileResponse(d["css_path"], media_type="text/css")
        if not d["mdd_path"]:
            raise HTTPException(404, "dictionary has no mdd")
        data = lookup.get_resource(d["mdd_path"], name)
        if data is None:
            raise HTTPException(404, f"resource not found: {name}")
        ctype = mimetypes.guess_type(name)[0] or "application/octet-stream"
        return Response(
            content=data,
            media_type=ctype,
            headers={"Cache-Control": "public, max-age=86400"},
        )

    web_dir = ROOT / "web"
    if web_dir.is_dir():
        app.mount("/", StaticFiles(directory=web_dir, html=True), name="web")
    return app


app = create_app()