"""Per-dictionary rendering-compatibility inspection (read-only).

Samples entries and flags rendering risks: oversized media (img/svg/audio),
inline <style> (CSS-leak risk), OS dark-mode media queries, webfont refs.
The universal fix is iframe isolation + NORMALIZE_CSS injected by the UI;
this op reports which dictionaries carry which risks for the inspection table.
"""
from __future__ import annotations

import re
from collections import Counter, defaultdict

from .mdxio import LazyMDict
from .ops import atomic

_PATTERNS = {
    "img": re.compile(r"<img\b", re.I),
    "svg": re.compile(r"<svg\b", re.I),
    "audio": re.compile(r"<audio\b", re.I),
    "inline_style": re.compile(r"<style\b", re.I),
    "dark_media": re.compile(r"prefers-color-scheme", re.I),
    "webfont": re.compile(r"@font-face|fonts\.googleapis|fonts\.gstatic", re.I),
}
_LABELS = {
    "img": "图片（需 max-width 归一化）",
    "svg": "SVG（需尺寸归一化）",
    "audio": "音频控件（需限宽）",
    "inline_style": "内联 <style>（CSS 泄漏风险，iframe 隔离）",
    "dark_media": "词典自带深色媒体查询（与应用主题冲突）",
    "webfont": "外部字体引用（可能缺失/加载失败）",
}


@atomic
def inspect_compatibility(mdx_path: str, sample: int = 300) -> dict:
    """Sample entries and report rendering-compatibility risks."""
    reader = LazyMDict(mdx_path)
    keys = reader.keys()
    total = len(keys)
    step = max(1, total // sample) if total else 1
    picked = keys[::step][:sample]
    counts: Counter = Counter()
    samples: dict = defaultdict(list)
    for key in picked:
        html = "".join(reader.get_html(key))
        for kind, pat in _PATTERNS.items():
            if pat.search(html):
                counts[kind] += 1
                if len(samples[kind]) < 5:
                    samples[kind].append(key)
    issues = [
        {"type": k, "label": _LABELS[k], "count": counts[k], "samples": samples[k]}
        for k in _PATTERNS
        if counts[k]
    ]
    return {"mdx_path": mdx_path, "total_entries": total, "sampled": len(picked), "issues": issues}