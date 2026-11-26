"""Tag display registry: maps internal tag ids to user-readable label/color.

The UI must never show internal ids (e.g. ``ja_zh``). This module is the
single source of truth for display mapping; unknown ids fall back to a
neutral display so raw internal fields never leak.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

from .ops import atomic

_HEX_RE = re.compile(r"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$")

UNKNOWN = "unknown"

# internal -> label / color / bg / order
_DEFAULTS: dict[str, dict] = {
    "ja_zh": {"label": "日中", "color": "#D64545", "bg": "#FDECEC", "order": 10},
    "zh_ja": {"label": "中日", "color": "#2F6FED", "bg": "#EAF1FE", "order": 20},
    "ja_ja": {"label": "日日", "color": "#1F9D55", "bg": "#E8F6EE", "order": 30},
    "dual": {"label": "双解", "color": "#0E7C86", "bg": "#E6F4F5", "order": 40},
    "grammar": {"label": "语法", "color": "#8A5CF6", "bg": "#F2EDFE", "order": 50},
    "pitch": {"label": "音调", "color": "#C77700", "bg": "#FFF3E0", "order": 60},
    "thesaurus": {"label": "类语", "color": "#B5479A", "bg": "#F8EDF5", "order": 70},
    "kanji": {"label": "汉字", "color": "#5C6673", "bg": "#EEF0F3", "order": 80},
    "etymology": {"label": "语源", "color": "#7A6A2F", "bg": "#F3F0E2", "order": 90},
    "other": {"label": "其他", "color": "#5C6673", "bg": "#EEF0F3", "order": 100},
    UNKNOWN: {"label": "未分类", "color": "#5C6673", "bg": "#EEF0F3", "order": 999},
}


def _validate_color(value: str, field: str) -> None:
    if not isinstance(value, str) or not _HEX_RE.match(value):
        raise ValueError(f"{field} 必须是 #RGB 或 #RRGGBB 十六进制颜色，收到：{value!r}")


def _load_overrides(config_path: str | Path | None) -> dict:
    if not config_path:
        return {}
    p = Path(config_path)
    if not p.exists():
        return {}
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError):
        return {}
    return data if isinstance(data, dict) else {}


def display_for(internal: str, registry: dict[str, dict]) -> dict:
    """Pure: resolve a display dict for an internal tag, with fallback.

    Never returns the internal id as the label.
    """
    entry = registry.get(internal) or registry.get(UNKNOWN) or _DEFAULTS[UNKNOWN]
    return {
        "label": entry.get("label") or _DEFAULTS[UNKNOWN]["label"],
        "color": entry.get("color") or _DEFAULTS[UNKNOWN]["color"],
        "bg": entry.get("bg") or _DEFAULTS[UNKNOWN]["bg"],
        "order": entry.get("order", 999),
    }


@atomic
def get_tag_display(config_path: str | None = None) -> dict:
    """Return the full internal->display registry (defaults + overrides)."""
    registry = {k: dict(v) for k, v in _DEFAULTS.items()}
    for internal, override in _load_overrides(config_path).items():
        if not isinstance(override, dict):
            continue
        base = dict(registry.get(internal, _DEFAULTS[UNKNOWN]))
        for field in ("label", "color", "bg", "order"):
            if field in override:
                base[field] = override[field]
        registry[internal] = base
    return registry


@atomic
def set_tag_display_mapping(
    config_path: str,
    internal: str,
    label: str | None = None,
    color: str | None = None,
    bg: str | None = None,
    order: int | None = None,
) -> dict:
    """Persist a display override for one internal tag (config layer)."""
    if not internal or not isinstance(internal, str):
        raise ValueError("internal 标签 id 不能为空")
    if color is not None:
        _validate_color(color, "color")
    if bg is not None:
        _validate_color(bg, "bg")
    if label is not None and not label.strip():
        raise ValueError("label 显示名不能为空")
    p = Path(config_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    overrides = _load_overrides(p)
    entry = dict(overrides.get(internal, {}))
    if label is not None:
        entry["label"] = label.strip()
    if color is not None:
        entry["color"] = color
    if bg is not None:
        entry["bg"] = bg
    if order is not None:
        entry["order"] = int(order)
    overrides[internal] = entry
    p.write_text(json.dumps(overrides, ensure_ascii=False, indent=2), encoding="utf-8")
    return get_tag_display(str(p))[internal]