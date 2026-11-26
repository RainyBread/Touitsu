"""Dictionary repair workbench core: diagnose -> repair -> repack -> verify.

Generalizes the entry-link alias repair from make_dict/fix_thesaurus.py.
Repairs always write a NEW mdx under data/repair/; source files are never
modified (read-only constraint).
"""
from __future__ import annotations

import html as html_mod
import re
from collections import OrderedDict, defaultdict
from pathlib import Path

from mdict_utils.base.writemdict import MDictWriter

from .mdxio import LazyMDict
from .ops import atomic

_ENTRY_HREF_RE = re.compile(r'href="entry://([^"]+)"')
_LINK_PREFIX = "@@@LINK="


def load_entries(mdx_path: str | Path) -> "OrderedDict[str, str]":
    reader = LazyMDict(mdx_path)
    entries: OrderedDict[str, str] = OrderedDict()
    for key in reader.keys():
        if key in entries:
            continue
        parts = reader.get_html(key)
        entries[key] = "<hr>".join(parts)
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
            target = html_mod.unescape(m.group(1))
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
    """Rewrite entry:// targets to space-free aliases/keys where resolvable."""
    keys = set(entries)
    _, target_to_aliases = _alias_index(entries)
    stats = {"rewritten": 0, "unresolved": 0}
    out = OrderedDict()
    for key, body in entries.items():
        def repl(m: re.Match) -> str:
            target = html_mod.unescape(m.group(1))
            alias = _resolve_target(target, keys, target_to_aliases)
            if alias is None or alias == target:
                if alias is None:
                    stats["unresolved"] += 1
                return m.group(0)
            stats["rewritten"] += 1
            return f'href="entry://{html_mod.escape(alias, quote=True)}"'
        out[key] = _ENTRY_HREF_RE.sub(repl, body)
    return out, stats


def drop_empty(entries: dict) -> tuple[dict, dict]:
    out = OrderedDict((k, v) for k, v in entries.items() if v.strip() or v.startswith(_LINK_PREFIX))
    return out, {"removed": len(entries) - len(out)}


_REPAIR_OPS = {"fix_entry_links": fix_entry_links, "drop_empty": drop_empty}


@atomic
def diagnose_dictionary(mdx_path: str) -> dict:
    """Scan a dictionary and report repairable issues (read-only)."""
    return diagnose_entries(load_entries(mdx_path))


@atomic
def repair_dictionary(
    mdx_path: str, ops: list[str], output_dir: str, title: str | None = None
) -> dict:
    """Apply repair ops and repack to a NEW mdx under output_dir (source untouched)."""
    entries = load_entries(mdx_path)
    before = diagnose_entries(entries)
    stats = {}
    for op in ops:
        fn = _REPAIR_OPS.get(op)
        if fn is None:
            raise ValueError(f"未知修复算子：{op}")
        entries, s = fn(entries)
        stats[op] = s
    after = diagnose_entries(entries)
    out_dir = Path(output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    src = Path(mdx_path)
    out_path = out_dir / f"{src.stem}.repaired.mdx"
    info = LazyMDict(mdx_path).header_info()
    writer = MDictWriter(
        dict(entries),
        title=title or info["title"] or src.stem,
        description=info["description"],
    )
    with open(out_path, "wb") as f:
        writer.write(f)
    return {
        "output_path": str(out_path),
        "ops": ops,
        "stats": stats,
        "before": before,
        "after": after,
        "entries_before": before["total_entries"],
        "entries_after": after["total_entries"],
    }


@atomic
def verify_repair(mdx_path: str) -> dict:
    """Re-open a repaired mdx and re-diagnose to confirm issues reduced."""
    return diagnose_entries(load_entries(mdx_path))