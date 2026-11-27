"""Read-only server-side directory browser for GUI folder selection.

Browsers cannot hand the server an absolute folder path from a file input;
this small API lets the local/session user navigate the host filesystem.
"""
from __future__ import annotations

import string
from pathlib import Path

from .ops import atomic


def _drives() -> list[Path]:
    out = []
    for letter in string.ascii_uppercase:
        p = Path(f"{letter}:/")
        try:
            if p.exists():
                out.append(p)
        except OSError:
            pass
    if not out:
        out.append(Path("/"))
    home = Path.home()
    if home.exists() and home not in out:
        out.append(home)
    return out


@atomic
def roots() -> list[dict]:
    """List filesystem roots useful for picking a dictionary folder."""
    return [{"name": str(p), "path": str(p)} for p in _drives()]


@atomic
def list_dir(path: str) -> dict:
    """List immediate child directories (no recursive scan, no symlinks)."""
    p = Path(path).expanduser()
    if not p.exists() or not p.is_dir():
        raise ValueError(f"目录不存在：{path}")
    dirs = []
    try:
        entries = sorted(p.iterdir(), key=lambda x: x.name.lower())
    except PermissionError:
        raise ValueError(f"无法读取：{path}（权限不足）")
    for child in entries:
        try:
            if child.name.startswith(".") or child.name.startswith("$"):
                continue
            if child.is_symlink() or not child.is_dir():
                continue
        except OSError:
            continue
        dirs.append({"name": child.name, "path": str(child)})
    return {
        "path": str(p.resolve()),
        "parent": str(p.resolve().parent) if p.resolve().parent != p.resolve() else None,
        "dirs": dirs,
    }
