"""Source-root configuration: where to scan for dictionaries.

Backward compatible: when no config file exists, callers fall back to the
default sibling folders (mdicts/mdict2). Adding a dictionary only requires
pointing at a folder; no code edits.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

from .ops import atomic


def _default_roots() -> list[str]:
    root = Path(__file__).resolve().parents[3]
    return [str(root.parent / "mdicts"), str(root.parent / "mdict2")]


NETWORK_MODES = ("localhost", "lan", "off")


def default_unidic_path() -> str:
    root = Path(__file__).resolve().parents[3]
    return str(root.parent / "unidic-cwj-202512")


def resolve_unidic_path(config_path: str) -> str:
    configured = str(get_config(config_path).get("unidic", {}).get("path") or "").strip()
    return configured or default_unidic_path()


def _defaults() -> dict:
    return {
        "source_roots": _default_roots(),
        "ranking": {"frequency": {"enabled": False}},
        "network": {"mode": "localhost", "mdns_name": "touitsu"},
        "security": {
            "allow_dictionary_scripts": False,
            "allow_external_resources": False,
        },
        "unidic": {"path": ""},
        "search": {"unidic_lemma": False, "masonry_mode": "row"},
    }


def _merge(base: dict, override: dict) -> dict:
    out = dict(base)
    for k, v in (override or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _merge(out[k], v)
        else:
            out[k] = v
    return out


def _read(config_path: str | Path) -> dict:
    p = Path(config_path)
    if p.exists():
        try:
            data = json.loads(p.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                return data
        except (json.JSONDecodeError, OSError):
            pass
    return {}


@atomic
def get_config(config_path: str) -> dict:
    """Load full config (source roots + ranking + network), seeding defaults."""
    return _merge(_defaults(), _read(config_path))


@atomic
def set_setting(config_path: str, dotted_key: str, value) -> dict:
    """Set a nested config value (e.g. ranking.frequency.enabled, network.mode)."""
    cfg = get_config(config_path)
    parts = dotted_key.split(".")
    bool_keys = {
        ("ranking", "frequency", "enabled"),
        ("security", "allow_dictionary_scripts"),
        ("security", "allow_external_resources"),
        ("search", "unidic_lemma"),
    }
    if tuple(parts) in bool_keys:
        if not isinstance(value, bool):
            raise ValueError(f"{dotted_key} 必须为布尔值")
    elif parts == ["network", "mode"]:
        if value not in NETWORK_MODES:
            raise ValueError(f"network.mode 必须为 {NETWORK_MODES} 之一")
    elif parts == ["network", "mdns_name"]:
        value = str(value).strip()
        if not re.fullmatch(r"[a-zA-Z0-9-]{1,63}", value):
            raise ValueError("mdns_name 仅允许字母/数字/连字符，1-63 字符")
    elif parts == ["unidic", "path"]:
        value = str(value or "").strip()
    elif parts == ["search", "masonry_mode"]:
        if value not in ("row", "column"):
            raise ValueError("search.masonry_mode 必须为 row 或 column")
    else:
        raise ValueError(f"未知配置项：{dotted_key}")
    node = cfg
    for p in parts[:-1]:
        node = node.setdefault(p, {})
    node[parts[-1]] = value
    p = Path(config_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(cfg, ensure_ascii=False, indent=2), encoding="utf-8")
    return cfg


@atomic
def validate_root(path: str) -> dict:
    """Validate one source root; return status with actionable error."""
    p = Path(path)
    if not p.exists():
        return {"path": path, "ok": False, "error": f"目录不存在：{path}"}
    if not p.is_dir():
        return {"path": path, "ok": False, "error": f"不是文件夹：{path}"}
    try:
        count = sum(1 for _ in p.rglob("*.mdx"))
    except PermissionError:
        return {"path": path, "ok": False, "error": f"无法读取：{path}（权限不足）"}
    if count == 0:
        return {"path": path, "ok": False, "error": f"未发现 .mdx 文件：{path}"}
    return {"path": path, "ok": True, "mdx_count": count}


@atomic
def set_config(config_path: str, source_roots: list[str]) -> dict:
    """Persist source roots after validating each; keep unrelated settings."""
    roots: list[str] = []
    for r in source_roots:
        text = str(Path(r)).strip()
        if text and text not in roots:
            roots.append(text)
    results = [validate_root(r) for r in roots]
    bad = [r for r in results if not r["ok"]]
    if bad:
        raise ValueError("；".join(r["error"] for r in bad))
    cfg = get_config(config_path)
    cfg["source_roots"] = roots
    p = Path(config_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(cfg, ensure_ascii=False, indent=2), encoding="utf-8")
    return cfg