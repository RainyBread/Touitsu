"""Dictionary repair workbench core: diagnose -> repair -> repack -> verify.

Generalizes the entry-link alias repair from make_dict/fix_thesaurus.py.
Repairs always write a NEW mdx under data/repair/; source files are never
modified (read-only constraint).
"""
from __future__ import annotations

import html as html_mod
import json
import os
import re
import shutil
import time
from collections import OrderedDict, defaultdict
from pathlib import Path

from mdict_utils.base.writemdict import MDictWriter

from .mdxio import LazyMDict
from .ops import atomic

_ENTRY_HREF_RE = re.compile(r"""href=(["'])entry://(.*?)\1""", re.I)
_LINK_PREFIX = "@@@LINK="


def load_entries(
    mdx_path: str | Path,
    progress=None,
    cancel=None,
) -> "OrderedDict[str, str]":
    reader = LazyMDict(mdx_path)
    entries: OrderedDict[str, str] = OrderedDict()
    keys = reader.keys()
    total = len(keys)
    for i, key in enumerate(keys):
        if key in entries:
            continue
        if cancel is not None and i % 500 == 0:
            cancel()
        parts = reader.get_html(key)
        entries[key] = "<hr>".join(parts)
        if progress is not None and i % 500 == 0:
            progress(i, total)
    if progress is not None:
        progress(total, total)
    return entries


def _alias_index(entries: dict) -> tuple[dict, dict]:
    alias_to_target = {}
    target_to_aliases = defaultdict(list)
    for k, v in entries.items():
        if v.startswith(_LINK_PREFIX):
            target = v[len(_LINK_PREFIX):].strip()
            alias_to_target[k] = target
            target_to_aliases[target].append(k)
    return alias_to_target, target_to_aliases


def _resolve_target(target: str, keys: set, target_to_aliases: dict) -> str | None:
    if target in keys and " " not in target:
        return target
    cands = target_to_aliases.get(target, [])
    space_free = [a for a in cands if " " not in a]
    if space_free:
        return sorted(space_free, key=lambda x: (len(x), x))[0]
    stripped = target.replace(" ", "")
    if stripped in keys:
        return stripped
    if cands:
        return sorted(cands, key=lambda x: (len(x), x))[0]
    return None


def diagnose_entries(entries: dict) -> dict:
    """Pure diagnostics over an entries mapping."""
    keys = set(entries)
    _, target_to_aliases = _alias_index(entries)
    space_samples, dead_samples, empty_samples = [], [], []
    n_space = n_dead = n_empty = n_links = 0
    for key, body in entries.items():
        if not body.strip() and not body.startswith(_LINK_PREFIX):
            n_empty += 1
            if len(empty_samples) < 20:
                empty_samples.append(key)
        for m in _ENTRY_HREF_RE.finditer(body):
            target = html_mod.unescape(m.group(2))
            n_links += 1
            if " " in target:
                n_space += 1
                if len(space_samples) < 20:
                    space_samples.append(f"{key} → {target}")
            if _resolve_target(target, keys, target_to_aliases) is None:
                n_dead += 1
                if len(dead_samples) < 20:
                    dead_samples.append(f"{key} → {target}")
    return {
        "total_entries": len(entries),
        "total_links": n_links,
        "findings": [
            {"id": "entry_links_with_spaces", "label": "entry:// 链接含空格", "count": n_space, "samples": space_samples},
            {"id": "dead_entry_links", "label": "entry:// 死链", "count": n_dead, "samples": dead_samples},
            {"id": "empty_entries", "label": "空词条", "count": n_empty, "samples": empty_samples},
        ],
    }


def fix_entry_links(entries: dict) -> tuple[dict, dict]:
    """Rewrite entry:// targets to space-free aliases/keys where resolvable.

    Leading/trailing whitespace is removed even when the target key is still
    missing: the benchmark's ``entry:// 猫 `` links had no matching space-free
    key, so the old "only rewrite when resolvable" rule left all 20 links
    untouched while the UI still reported success.
    """
    keys = set(entries)
    _, target_to_aliases = _alias_index(entries)
    stats = {"rewritten": 0, "unresolved": 0}
    out = OrderedDict()
    for key, body in entries.items():
        def repl(m: re.Match) -> str:
            target = html_mod.unescape(m.group(2))
            trimmed = target.strip()
            alias = _resolve_target(trimmed, keys, target_to_aliases)
            final = alias or trimmed
            if alias is None:
                stats["unresolved"] += 1
            if final == target:
                return m.group(0)
            stats["rewritten"] += 1
            quote = m.group(1)
            return f'href={quote}entry://{html_mod.escape(final, quote=True)}{quote}'
        out[key] = _ENTRY_HREF_RE.sub(repl, body)
    return out, stats


def drop_empty(entries: dict) -> tuple[dict, dict]:
    out = OrderedDict((k, v) for k, v in entries.items() if v.strip() or v.startswith(_LINK_PREFIX))
    return out, {"removed": len(entries) - len(out)}


_REPAIR_OPS = {"fix_entry_links": fix_entry_links, "drop_empty": drop_empty}


@atomic
def diagnose_dictionary(
    mdx_path: str,
    progress=None,
    cancel=None,
) -> dict:
    """Scan a dictionary and report repairable issues (read-only).

    Two streaming passes keep only keys/aliases in memory instead of every
    HTML body. ``progress(phase, done, total, percent)`` is optional.
    """
    reader = LazyMDict(mdx_path)
    all_keys = reader.keys()
    unique_keys = list(dict.fromkeys(all_keys))
    total = len(unique_keys)
    keys = set(unique_keys)
    alias_to_target: dict[str, str] = {}
    target_to_aliases: dict[str, list[str]] = defaultdict(list)

    for i, key in enumerate(unique_keys):
        if cancel is not None and i % 500 == 0:
            cancel()
        body = "<hr>".join(reader.get_html(key))
        if body.startswith(_LINK_PREFIX):
            target = body[len(_LINK_PREFIX):].strip()
            alias_to_target[key] = target
            target_to_aliases[target].append(key)
        if progress is not None and i % 500 == 0:
            progress("读取词条", i, total, 50.0 * i / max(1, total))

    space_samples, dead_samples, empty_samples = [], [], []
    n_space = n_dead = n_empty = n_links = 0
    for i, key in enumerate(unique_keys):
        if cancel is not None and i % 500 == 0:
            cancel()
        body = "<hr>".join(reader.get_html(key))
        if not body.strip() and not body.startswith(_LINK_PREFIX):
            n_empty += 1
            if len(empty_samples) < 20:
                empty_samples.append(key)
        for m in _ENTRY_HREF_RE.finditer(body):
            target = html_mod.unescape(m.group(2))
            n_links += 1
            if " " in target:
                n_space += 1
                if len(space_samples) < 20:
                    space_samples.append(f"{key} → {target}")
            if _resolve_target(target, keys, target_to_aliases) is None:
                n_dead += 1
                if len(dead_samples) < 20:
                    dead_samples.append(f"{key} → {target}")
        if progress is not None and i % 500 == 0:
            progress(
                "检查链接", i, total, 50.0 + 50.0 * i / max(1, total)
            )
    if progress is not None:
        progress("汇总", total, total, 100.0)
    duplicate_keys = len(all_keys) - len(unique_keys)
    return {
        "total_entries": len(unique_keys),
        "total_links": n_links,
        "duplicate_keys": duplicate_keys,
        "findings": [
            {"id": "entry_links_with_spaces", "label": "entry:// 链接含空格", "count": n_space, "samples": space_samples},
            {"id": "dead_entry_links", "label": "entry:// 死链", "count": n_dead, "samples": dead_samples},
            {"id": "empty_entries", "label": "空词条", "count": n_empty, "samples": empty_samples},
            {"id": "duplicate_keys", "label": "重复词头（修复会合并）", "count": duplicate_keys, "samples": []},
        ],
    }


@atomic
def repair_dictionary(
    mdx_path: str,
    ops: list[str],
    output_dir: str,
    title: str | None = None,
    progress=None,
    cancel=None,
    allow_large: bool = False,
    max_entries: int = 350000,
) -> dict:
    """Apply repair ops and repack to a NEW mdx under output_dir (source untouched)."""
    unknown = [op for op in ops if op not in _REPAIR_OPS]
    if unknown:
        raise ValueError(f"未知修复算子：{unknown[0]}")
    src = Path(mdx_path)
    reader = LazyMDict(mdx_path)
    total = len(reader)
    if total > max_entries and not allow_large:
        raise ValueError(
            f"词典含 {total} 个词条，超过修复上限 {max_entries}；"
            "请拆分/确认后使用 allow_large 显式继续"
        )

    def report(phase, done, total_, percent):
        if cancel is not None:
            cancel()
        if progress is not None:
            progress(phase, done, total_, percent)

    report("读取词条", 0, total, 0.0)
    entries = load_entries(
        mdx_path,
        progress=lambda d, t: report("读取词条", d, t, 30.0 * d / max(1, t)),
        cancel=cancel,
    )
    before = diagnose_entries(entries)
    # load_entries() keeps the first record for a duplicate key; preserve the
    # pre-dedupe count so the repack warning is truthful.
    before["duplicate_keys"] = max(0, total - len(entries))
    report("修复前诊断", total, total, 40.0)
    stats = {}
    for idx, op in enumerate(ops):
        entries, s = _REPAIR_OPS[op](entries)
        stats[op] = s
        report("应用修复", idx + 1, len(ops), 45.0 + 15.0 * (idx + 1) / len(ops))
    after = diagnose_entries(entries)
    report("修复后诊断", total, total, 65.0)

    out_dir = Path(output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    out_path = out_dir / f"{src.stem}.repaired.{stamp}.mdx"
    tmp_path = out_dir / f".{src.stem}.{stamp}.tmp"
    info = reader.header_info()
    writer = MDictWriter(
        dict(entries),
        title=title or info["title"] or src.stem,
        description=info["description"],
    )
    try:
        with open(tmp_path, "wb") as f:
            writer.write(f)
        report("写入新 mdx", 1, 1, 92.0)
        os.replace(tmp_path, out_path)
    except Exception:
        try:
            tmp_path.unlink()
        except OSError:
            pass
        raise

    warnings = []
    if reader._md._version >= 3:
        warnings.append("输出为 MDict 2.0；v3 输入会降级")
    if before.get("duplicate_keys"):
        warnings.append(f"重复词头 {before['duplicate_keys']} 个会在输出中合并")
    if not (src.parent / f"{src.stem}.mdd").exists():
        warnings.append("源目录没有同名 mdd；输出不包含音频/图片资源")
    copied_css = []
    for css in sorted(src.parent.glob("*.css")):
        try:
            shutil.copy2(css, out_dir / css.name)
            copied_css.append(css.name)
        except OSError:
            pass
    manifest = {
        "source": str(src.resolve()),
        "output": str(out_path),
        "ops": ops,
        "stats": stats,
        "copied_css": copied_css,
        "warnings": warnings,
        "created_at": stamp,
    }
    (out_dir / f"{src.stem}.repaired.manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    try:
        verify = verify_repair(str(out_path))
    except Exception as exc:
        verify = {"error": str(exc)}
    report("校验完成", total, total, 100.0)
    return {
        "output_path": str(out_path),
        "ops": ops,
        "stats": stats,
        "before": before,
        "after": after,
        "entries_before": before["total_entries"],
        "entries_after": after["total_entries"],
        "warnings": warnings,
        "copied_css": copied_css,
        "verify": verify,
    }


@atomic
def verify_repair(mdx_path: str) -> dict:
    """Re-open a repaired mdx and re-diagnose to confirm issues reduced."""
    return diagnose_entries(load_entries(mdx_path))