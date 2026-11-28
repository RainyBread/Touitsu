"""Configurable source -> intermediate -> MDX build pipeline.

This is the first executable slice of roadmap M4. It deliberately has no
per-dictionary scripts: JSONL/JSON, CSV/TSV and HTML sources all produce the
same :class:`BuildEntry` intermediate, then one packer and verifier handle the
output. The original source is only read, never rewritten.

Supported contracts
-------------------
JSONL/JSON
    Objects use ``word``/``headword``/``title``/``key`` by default. Raw HTML
    can be supplied via ``html``/``body``/``content``/``definition_html``;
    otherwise kaikki/Wiktionary-style fields (``pos``, ``senses``, ``sounds``,
    ``etymology_text``) are rendered to readable HTML.

CSV/TSV
    The key and HTML columns are configurable. Without an HTML column, the
    remaining cells are rendered as a definition list.

HTML
    A file (or directory of files) where each ``[data-key]`` element is one
    entry. See :func:`parse_source` for the fallback when no selector matches.
"""
from __future__ import annotations

import csv
import hashlib
import html as html_mod
import io
import json
import os
import re
import time
from collections import OrderedDict
from dataclasses import dataclass, field
from pathlib import Path

from bs4 import BeautifulSoup
from mdict_utils.base.writemdict import MDictWriter

from ..mdxio import LazyMDict
from ..ops import atomic
from ..repair import diagnose_entries, load_entries

_KEY_FIELDS = ("word", "headword", "term", "title", "key")
_HTML_FIELDS = ("html", "body", "content", "definition_html", "definition", "meaning", "gloss")
_ALIAS_FIELDS = ("aliases", "alias", "redirects", "alt_forms")
_ALIAS_SPLIT_RE = re.compile(r"[,，、;；|]")


@dataclass
class BuildEntry:
    """One source entry before MDX packing.

    ``html`` is the entry body (a fragment, not a document). ``aliases`` become
    ``@@@LINK=<key>`` records so existing lookup/repair behavior applies.
    """

    key: str
    html: str
    aliases: list[str] = field(default_factory=list)
    source_anchor: str = ""


def _cfg_str(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, (list, tuple)):
        return ", ".join(str(v) for v in value)
    return str(value)


def _pick(record: dict, preferred: str, fallbacks: tuple[str, ...]) -> object:
    if preferred:
        if preferred not in record:
            raise ValueError(f"缺少列/字段：{preferred}")
        return record.get(preferred)
    for name in fallbacks:
        value = record.get(name)
        if value not in (None, "", [], {}):
            return value
    return ""


def _split_aliases(value: object) -> list[str]:
    if value is None:
        return []
    if isinstance(value, str):
        text = value.strip()
        return [part.strip() for part in _ALIAS_SPLIT_RE.split(text) if part.strip()]
    if isinstance(value, dict):
        value = value.get("form") or value.get("word") or value.get("key")
        return [str(value).strip()] if value else []
    if isinstance(value, (list, tuple)):
        out: list[str] = []
        for item in value:
            if isinstance(item, dict):
                item = item.get("form") or item.get("word") or item.get("key")
            if item not in (None, ""):
                out.extend(_split_aliases(item))
        return out
    return []


def _anchor_attr(anchor: str) -> str:
    return (
        ' data-source-anchor="' + html_mod.escape(anchor, quote=True) + '"'
        if anchor else ""
    )


def _wrap_html(body: str, anchor: str = "") -> str:
    body = str(body or "").strip()
    return f'<div class="touitsu-built"{_anchor_attr(anchor)}>{body}</div>'


def _render_record(record: dict, key: str, anchor: str) -> str:
    """Render a kaikki-like JSON object without requiring its full schema."""
    parts = [
        f'<div class="touitsu-built touitsu-kaikki"{_anchor_attr(anchor)}>'
    ]
    pos = _cfg_str(record.get("pos"))
    if pos:
        parts.append(f'<p class="pos">{html_mod.escape(pos)}</p>')
    sounds = record.get("sounds") or []
    if isinstance(sounds, dict):
        sounds = [sounds]
    ipas = []
    for sound in sounds if isinstance(sounds, list) else []:
        if isinstance(sound, dict):
            ipa = sound.get("ipa") or sound.get("enpr")
            if ipa:
                ipas.append(str(ipa))
        elif sound:
            ipas.append(str(sound))
    if ipas:
        parts.append(
            '<p class="pronunciation">'
            + " / ".join(html_mod.escape(x) for x in ipas)
            + "</p>"
        )

    senses = record.get("senses") or []
    if isinstance(senses, dict):
        senses = [senses]
    rendered_senses = []
    for sense in senses if isinstance(senses, list) else []:
        if not isinstance(sense, dict):
            if sense:
                rendered_senses.append(f"<li>{html_mod.escape(str(sense))}</li>")
            continue
        glosses = sense.get("glosses") or sense.get("gloss") or sense.get("raw_glosses") or []
        if isinstance(glosses, str):
            glosses = [glosses]
        gloss_html = "; ".join(html_mod.escape(str(g)) for g in glosses if g)
        tags = sense.get("tags") or []
        if tags:
            gloss_html += (
                ' <span class="sense-tags">('
                + ", ".join(html_mod.escape(str(t)) for t in tags)
                + ")</span>"
            )
        examples = sense.get("examples") or []
        if isinstance(examples, dict):
            examples = [examples]
        example_html = ""
        if examples and isinstance(examples, list):
            ex = []
            for example in examples:
                if isinstance(example, dict):
                    text = example.get("text") or example.get("example") or example.get("japanese")
                    english = example.get("english") or example.get("translation")
                    if text:
                        item = html_mod.escape(str(text))
                        if english:
                            item += " — " + html_mod.escape(str(english))
                        ex.append(f'<span class="example">{item}</span>')
                elif example:
                    ex.append(f'<span class="example">{html_mod.escape(str(example))}</span>')
            if ex:
                example_html = '<div class="examples">' + "<br>".join(ex) + "</div>"
        if gloss_html or example_html:
            rendered_senses.append(f"<li>{gloss_html}{example_html}</li>")
    if rendered_senses:
        parts.append("<ol>" + "".join(rendered_senses) + "</ol>")

    if not rendered_senses:
        fallback = _pick(
            record, "", ("definition", "meaning", "gloss", "glosses", "description")
        )
        if fallback:
            if isinstance(fallback, (list, tuple)):
                fallback = "; ".join(str(x) for x in fallback)
            parts.append(f"<p>{html_mod.escape(str(fallback))}</p>")

    etymology = _cfg_str(record.get("etymology_text"))
    if etymology:
        parts.append(f'<p class="etymology">{html_mod.escape(etymology)}</p>')
    if key and not rendered_senses:
        parts.append(f"<p>{html_mod.escape(key)}</p>")
    parts.append("</div>")
    return "\n".join(parts)


def _entry_from_record(
    record: dict,
    key_column: str,
    html_column: str,
    anchor: str,
    aliases: list[str] | None = None,
) -> BuildEntry:
    key = _cfg_str(_pick(record, key_column, _KEY_FIELDS)).strip()
    if not key:
        raise ValueError(f"{anchor}: 缺少词头（可用 word/headword/title/key 或 key_column）")
    raw_html = _cfg_str(_pick(record, html_column, _HTML_FIELDS)).strip()
    body = raw_html or _render_record(record, key, anchor)
    entry_aliases = list(aliases or [])
    for field_name in _ALIAS_FIELDS:
        entry_aliases.extend(_split_aliases(record.get(field_name)))
    forms = record.get("forms") or []
    if isinstance(forms, dict):
        forms = [forms]
    for form in forms:
        entry_aliases.extend(_split_aliases(form))
    seen = {key}
    clean_aliases = []
    for alias in entry_aliases:
        alias = alias.strip()
        if alias and alias not in seen:
            seen.add(alias)
            clean_aliases.append(alias)
    return BuildEntry(
        key=key,
        html=body,
        aliases=clean_aliases,
        source_anchor=anchor,
    )


def _read_text(path: Path, encoding: str) -> str:
    return path.read_text(encoding=encoding, errors="replace")


def _parse_jsonl(path: Path, key_column: str, html_column: str, encoding: str) -> list[BuildEntry]:
    entries = []
    for line_no, line in enumerate(_read_text(path, encoding).splitlines(), 1):
        if not line.strip():
            continue
        try:
            record = json.loads(line)
        except json.JSONDecodeError as exc:
            raise ValueError(f"{path.name}:{line_no}: JSON 解析失败：{exc}") from exc
        if not isinstance(record, dict):
            raise ValueError(f"{path.name}:{line_no}: JSONL 每行必须是对象")
        anchor = f"{path.name}:{line_no}"
        entries.append(_entry_from_record(record, key_column, html_column, anchor))
    return entries


def _parse_json(path: Path, key_column: str, html_column: str, encoding: str) -> list[BuildEntry]:
    data = json.loads(_read_text(path, encoding))
    if isinstance(data, dict):
        records = data.get("entries") or data.get("data")
        if records is None:
            records = [data]
    elif isinstance(data, list):
        records = data
    else:
        raise ValueError(f"{path.name}: JSON 顶层必须是对象或数组")
    entries = []
    for i, record in enumerate(records, 1):
        if not isinstance(record, dict):
            raise ValueError(f"{path.name}: 第 {i} 条不是对象")
        entries.append(
            _entry_from_record(record, key_column, html_column, f"{path.name}:{i}")
        )
    return entries


def _parse_csv(path: Path, key_column: str, html_column: str, encoding: str) -> list[BuildEntry]:
    delimiter = "\t" if path.suffix.lower() == ".tsv" else ","
    text = _read_text(path, encoding)
    reader = csv.DictReader(io.StringIO(text), delimiter=delimiter)
    if not reader.fieldnames:
        raise ValueError(f"{path.name}: 缺少表头")
    key_col = key_column or next(
        (c for c in reader.fieldnames if c.strip().lower() in _KEY_FIELDS),
        reader.fieldnames[0],
    )
    if key_col not in reader.fieldnames:
        raise ValueError(f"{path.name}: 缺少主键列 {key_col}")
    if html_column and html_column not in reader.fieldnames:
        raise ValueError(f"{path.name}: 缺少 HTML 列 {html_column}")
    entries = []
    for row_no, row in enumerate(reader, 2):
        key = (row.get(key_col) or "").strip()
        if not key:
            continue
        raw = (row.get(html_column) or "").strip() if html_column else ""
        if raw:
            body = _wrap_html(raw, f"{path.name}:{row_no}")
        else:
            cells = [
                (name, value) for name, value in row.items()
                if name != key_col and value not in (None, "")
            ]
            body = _wrap_html(
                "<dl>" + "".join(
                    f"<dt>{html_mod.escape(str(name))}</dt>"
                    f"<dd>{html_mod.escape(str(value))}</dd>"
                    for name, value in cells
                ) + "</dl>",
                f"{path.name}:{row_no}",
            )
        aliases = _split_aliases(row.get("aliases"))
        entries.append(
            BuildEntry(key=key, html=body, aliases=aliases, source_anchor=f"{path.name}:{row_no}")
        )
    return entries


def _html_key(node, fallback: str = "") -> str:
    for attr in ("data-key", "data-headword", "data-word", "id"):
        value = node.get(attr)
        if value:
            return str(value).strip()
    heading = node.find(["h1", "h2", "h3"])
    if heading and heading.get_text(strip=True):
        return heading.get_text(strip=True)
    return fallback


def _parse_html_file(path: Path, selector: str, encoding: str) -> list[BuildEntry]:
    soup = BeautifulSoup(_read_text(path, encoding), "html.parser")
    nodes = soup.select(selector) if selector else []
    if not nodes:
        key = _html_key(soup, path.stem)
        root = soup.find("main") or soup.body or soup
        body = root.decode_contents() if hasattr(root, "decode_contents") else str(root)
        return [
            BuildEntry(
                key=key,
                html=_wrap_html(body, path.name),
                aliases=[],
                source_anchor=path.name,
            )
        ]
    entries = []
    for i, node in enumerate(nodes, 1):
        key = _html_key(node)
        if not key:
            raise ValueError(f"{path.name}: 第 {i} 个 {selector} 缺少 data-key/标题")
        aliases = _split_aliases(node.get("data-aliases"))
        body = node.decode_contents()
        entries.append(
            BuildEntry(
                key=key,
                html=_wrap_html(body, f"{path.name}:{i}"),
                aliases=aliases,
                source_anchor=f"{path.name}:{i}",
            )
        )
    return entries


def _detect_format(path: Path) -> str:
    suffix = path.suffix.lower()
    if suffix in (".jsonl", ".ndjson"):
        return "jsonl"
    if suffix == ".json":
        return "json"
    if suffix in (".csv",):
        return "csv"
    if suffix in (".tsv",):
        return "tsv"
    if suffix in (".html", ".htm"):
        return "html"
    raise ValueError(f"无法识别的源格式：{path.name}（支持 .jsonl/.json/.csv/.tsv/.html）")


def _parse_one(
    path: Path,
    fmt: str,
    key_column: str,
    html_column: str,
    html_selector: str,
    encoding: str,
) -> list[BuildEntry]:
    if fmt in ("", "auto"):
        fmt = _detect_format(path)
    if fmt in ("jsonl", "ndjson"):
        return _parse_jsonl(path, key_column, html_column, encoding)
    if fmt == "json":
        return _parse_json(path, key_column, html_column, encoding)
    if fmt in ("csv", "tsv"):
        return _parse_csv(path, key_column, html_column, encoding)
    if fmt in ("html", "htm"):
        return _parse_html_file(path, html_selector, encoding)
    raise ValueError(f"不支持的源格式：{fmt}")


@atomic
def parse_source(
    source: str,
    fmt: str = "auto",
    key_column: str = "",
    html_column: str = "",
    html_selector: str = "[data-key]",
    encoding: str = "utf-8",
) -> list[BuildEntry]:
    """Parse JSONL/JSON, CSV/TSV or HTML into BuildEntry records (read-only)."""
    root = Path(source)
    if not root.exists():
        raise FileNotFoundError(str(root))
    if root.is_dir():
        allowed = {".jsonl", ".ndjson", ".json", ".csv", ".tsv", ".html", ".htm"}
        files = sorted(
            p for p in root.rglob("*")
            if p.is_file() and p.suffix.lower() in allowed and not p.name.startswith(".")
        )
        if not files:
            raise ValueError(f"目录中没有可识别的源文件：{root}")
        out: list[BuildEntry] = []
        for file in files:
            out.extend(
                _parse_one(
                    file,
                    "auto" if fmt == "auto" else fmt,
                    key_column, html_column, html_selector, encoding,
                )
            )
        return out
    return _parse_one(root, fmt, key_column, html_column, html_selector, encoding)


def _merge_html(old: str, new: str) -> str:
    return f"{old}\n<hr>\n{new}" if old.strip() else new


@atomic
def to_intermediate(
    entries: list[BuildEntry],
    merge: str = "merge",
    emit_aliases: bool = True,
) -> dict[str, str]:
    """Merge BuildEntry records into the key -> HTML map consumed by the packer.

    ``merge`` is ``merge`` (default; join duplicates with ``<hr>``), ``first``
    or ``error``. Aliases become ``@@@LINK=<key>`` records unless disabled.
    """
    if merge not in ("merge", "first", "error"):
        raise ValueError("merge 仅支持 merge/first/error")
    out: OrderedDict[str, str] = OrderedDict()
    aliases: dict[str, str] = {}
    for entry in entries:
        key = (entry.key or "").strip()
        if not key:
            raise ValueError("词头不能为空")
        body = (entry.html or "").strip()
        if not body:
            raise ValueError(f"词头「{key}」没有正文")
        if key in out:
            if merge == "error":
                raise ValueError(f"重复词头：{key}")
            if merge == "merge":
                out[key] = _merge_html(out[key], body)
        else:
            out[key] = body
        if not emit_aliases:
            continue
        for raw_alias in entry.aliases or []:
            alias = raw_alias.strip()
            if not alias or alias == key:
                continue
            if alias in out:
                # A real headword always wins over an alias. Do not silently
                # replace readable content with a redirect.
                continue
            if alias in aliases and aliases[alias] != key:
                raise ValueError(
                    f"别名冲突：{alias} → {aliases[alias]} / {key}"
                )
            aliases[alias] = key
    for alias, target in aliases.items():
        # Real headwords win even when they appeared after the alias was
        # collected from an earlier record.
        if alias in out:
            continue
        out[alias] = f"@@@LINK={target}"
    return out


@atomic
def pack_mdx(
    entries: dict[str, str],
    output_path: str,
    title: str = "",
    description: str = "",
    overwrite: bool = False,
) -> dict:
    """Pack a key -> HTML map into a new MDX; never overwrite the source."""
    out = Path(output_path)
    if out.exists() and not overwrite:
        raise FileExistsError(f"输出已存在：{out}（需要 overwrite=true）")
    if not entries:
        raise ValueError("没有可打包的词条")
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name(f".{out.name}.{time.time_ns()}.tmp")
    writer = MDictWriter(
        dict(entries),
        title=title or out.stem,
        description=description or "Built by Touitsu",
    )
    try:
        with open(tmp, "wb") as f:
            writer.write(f)
        os.replace(tmp, out)
    except Exception:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise
    return {
        "output_path": str(out),
        "entries": len(entries),
        "bytes": out.stat().st_size,
        "title": title or out.stem,
    }


@atomic
def verify_pack(mdx_path: str, expected_entries: int | None = None) -> dict:
    """Re-open a packed MDX and verify count, empty entries and entry links."""
    reader = LazyMDict(mdx_path)
    entries = load_entries(mdx_path)
    report = diagnose_entries(entries)
    counts = {f["id"]: f["count"] for f in report["findings"]}
    aliases = sum(1 for body in entries.values() if body.startswith("@@@LINK="))
    total = len(entries)
    ok = (
        (expected_entries is None or total == expected_entries)
        and counts.get("dead_entry_links", 0) == 0
        and counts.get("empty_entries", 0) == 0
        and total > 0
    )
    return {
        "ok": ok,
        "total_entries": total,
        "record_count": len(reader),
        "aliases": aliases,
        "dead_entry_links": counts.get("dead_entry_links", 0),
        "empty_entries": counts.get("empty_entries", 0),
        "dead_samples": next(
            (f["samples"] for f in report["findings"] if f["id"] == "dead_entry_links"),
            [],
        ),
        "format": "mdx",
    }


def _source_digest(path: Path, exclude: Path | None = None) -> str:
    """Hash source bytes before/after build to prove the read-only contract."""
    digest = hashlib.sha256()
    if path.is_dir():
        files = sorted(p for p in path.rglob("*") if p.is_file())
        for file in files:
            if exclude is not None and file.resolve() == exclude.resolve():
                continue
            digest.update(str(file.relative_to(path)).encode("utf-8", "replace"))
            digest.update(file.read_bytes())
    else:
        digest.update(path.read_bytes())
    return digest.hexdigest()


@atomic
def build_dictionary(
    source: str,
    output_path: str = "",
    output_dir: str = "data/build",
    fmt: str = "auto",
    key_column: str = "",
    html_column: str = "",
    html_selector: str = "[data-key]",
    encoding: str = "utf-8",
    title: str = "",
    description: str = "",
    merge: str = "merge",
    emit_aliases: bool = True,
    overwrite: bool = False,
) -> dict:
    """Build one MDX from JSONL/JSON/CSV/TSV/HTML source (source stays read-only)."""
    source_path = Path(source)
    if output_path:
        out = Path(output_path)
    else:
        safe_stem = re.sub(r"[^0-9A-Za-z_.-]+", "_", source_path.stem) or "dictionary"
        out = Path(output_dir) / f"{safe_stem}.built.mdx"
    if out.resolve() == source_path.resolve():
        raise ValueError("输出路径不能与源文件相同")
    source_hash_before = _source_digest(source_path, exclude=out)
    entries = parse_source(
        source,
        fmt=fmt,
        key_column=key_column,
        html_column=html_column,
        html_selector=html_selector,
        encoding=encoding,
    )
    if not entries:
        raise ValueError("源文件没有解析出词条")
    merged = to_intermediate(entries, merge=merge, emit_aliases=emit_aliases)
    packed = pack_mdx(
        merged,
        str(out),
        title=title or source_path.stem,
        description=description or "Built by Touitsu",
        overwrite=overwrite,
    )
    verify = verify_pack(str(out), expected_entries=len(merged))
    source_hash_after = _source_digest(source_path, exclude=out)
    return {
        "source": str(source_path),
        "output_path": str(out),
        "parsed_entries": len(entries),
        "entries": len(merged),
        "packed": packed,
        "verify": verify,
        "source_sha256": source_hash_before,
        "source_unchanged": source_hash_before == source_hash_after,
    }
