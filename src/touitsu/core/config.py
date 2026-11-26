"""Source-root configuration: where to scan for dictionaries.

Backward compatible: when no config file exists, callers fall back to the
default sibling folders (mdicts/mdict2). Adding a dictionary only requires
pointing at a folder; no code edits.
"""
from __future__ import annotations

import json
from pathlib import Path

from .ops import atomic


def _default_roots() -> list[str]:
    root = Path(__file__).resolve().parents[3]
    return [str(root.parent / "mdicts"), str(root.parent / "mdict2")]


@atomic
def get_config(config_path: str) -> dict:
    """Load source-root config, seeding defaults when absent."""
    p = Path(config_path)
    if p.exists():
        try:
            data = json.loads(p.read_text(encoding="utf-8"))
            if isinstance(data, dict) and isinstance(data.get("source_roots"), list):
                return {"source_roots": [str(x) for x in data["source_roots"]]}
        except (json.JSONDecodeError, OSError):
            pass
    return {"source_roots": _default_roots()}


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
    """Persist source roots after validating each; reject invalid roots."""
    results = [validate_root(r) for r in source_roots]
    bad = [r for r in results if not r["ok"]]
    if bad:
        raise ValueError("；".join(r["error"] for r in bad))
    p = Path(config_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(
        json.dumps({"source_roots": source_roots}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    return {"source_roots": source_roots}