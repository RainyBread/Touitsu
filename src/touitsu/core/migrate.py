"""One-time storage migration: catalog schema/groups + index names.

Backups are written under ``data/backups/<timestamp>/``. Index files are
copied (never renamed), so a failed migration always leaves the legacy
indexes usable. ``rollback`` restores the catalog/config/tag-display backup
and removes only index files recorded as created by the migration.
"""
from __future__ import annotations

import json
import shutil
import time
from pathlib import Path

from . import catalog
from .config import get_config
from .mdxio import ensure_key_index, index_path_for, legacy_index_path_for
from .ops import atomic


def _stamp() -> str:
    return time.strftime("%Y%m%d-%H%M%S")


def _backup_files(data_dir: Path, backup_dir: Path) -> None:
    backup_dir.mkdir(parents=True, exist_ok=True)
    for name in ("catalog.db", "config.json", "tag_display.json"):
        src = data_dir / name
        if src.exists():
            shutil.copy2(src, backup_dir / name)


def _latest_backup(data_dir: Path) -> Path | None:
    root = data_dir / "backups"
    if not root.is_dir():
        return None
    dirs = sorted((p for p in root.iterdir() if p.is_dir()), key=lambda p: p.name)
    return dirs[-1] if dirs else None


def plan(data_dir: str | Path, source_roots: list[str] | None = None) -> dict:
    data_dir = Path(data_dir)
    catalog_db = str(data_dir / "catalog.db")
    cfg = get_config(str(data_dir / "config.json"))
    roots = source_roots if source_roots is not None else cfg["source_roots"]
    version = catalog.get_storage_version(catalog_db)
    items = []
    for d in catalog.list_dictionaries_readonly(catalog_db):
        items.append({
            "id": d["id"],
            "name": d["name"],
            "groups": d.get("groups") or [],
            "legacy_index": str(legacy_index_path_for(d["mdx_path"], data_dir / "index")),
            "index": str(index_path_for(d["mdx_path"], data_dir / "index")),
            "available": d.get("available", True),
        })
    return {
        "storage_version": version,
        "target_version": 2,
        "source_roots": roots,
        "root_names": [Path(r).name for r in roots if r],
        "items": items,
        "needs_migration": version < 2,
    }


@atomic
def apply(data_dir: str | Path, source_roots: list[str] | None = None) -> dict:
    """Back up, migrate schema/groups/index names, and keep legacy fallback."""
    data_dir = Path(data_dir)
    data_dir.mkdir(parents=True, exist_ok=True)
    catalog_db = str(data_dir / "catalog.db")
    config_path = str(data_dir / "config.json")
    cfg = get_config(config_path)
    roots = source_roots if source_roots is not None else cfg["source_roots"]
    stamp = _stamp()
    backup_dir = data_dir / "backups" / stamp
    # Back up BEFORE plan()/ensure_key_index() open the catalog (their
    # compatibility migrations may add columns on first connect).
    _backup_files(data_dir, backup_dir)
    index_dir = data_dir / "index"
    created: list[str] = []
    try:
        for d in catalog.list_dictionaries(catalog_db):
            if not d.get("available", True):
                continue
            target = index_path_for(d["mdx_path"], index_dir)
            existed = target.exists()
            ensure_key_index(d["mdx_path"], index_dir)
            if not existed and target.exists():
                created.append(str(target))
        group_stats = catalog.migrate_groups(catalog_db, roots)
        catalog.set_storage_version(catalog_db, 2)
        manifest = {
            "stamp": stamp,
            "storage_version": 2,
            "source_roots": roots,
            "created_indexes": created,
            "groups": group_stats,
        }
        (backup_dir / "index_manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        return {"ok": True, "backup_dir": str(backup_dir), "manifest": manifest}
    except Exception:
        # Restore catalog; remove only index files created during this run.
        for value in created:
            try:
                Path(value).unlink()
            except OSError:
                pass
        for name in ("catalog.db", "config.json", "tag_display.json"):
            src = backup_dir / name
            if src.exists():
                shutil.copy2(src, data_dir / name)
        raise


@atomic
def rollback(data_dir: str | Path) -> dict:
    """Restore the latest catalog backup and remove indexes created by it."""
    data_dir = Path(data_dir)
    backup_dir = _latest_backup(data_dir)
    if backup_dir is None:
        raise ValueError("没有可用的迁移备份")
    manifest_path = backup_dir / "index_manifest.json"
    manifest = {}
    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for value in manifest.get("created_indexes", []):
        try:
            Path(value).unlink()
        except OSError:
            pass
    for name in ("catalog.db", "config.json", "tag_display.json"):
        src = backup_dir / name
        if src.exists():
            shutil.copy2(src, data_dir / name)
    return {"ok": True, "backup_dir": str(backup_dir)}
