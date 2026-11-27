"""Stable dictionary identity derived from the resolved source path."""
from __future__ import annotations

import hashlib
from pathlib import Path


def dict_id_for(mdx_path: str | Path) -> str:
    return hashlib.sha1(str(Path(mdx_path).resolve()).encode("utf-8")).hexdigest()[:12]
