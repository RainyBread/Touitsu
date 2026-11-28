import sqlite3

from mdict_utils.base.writemdict import MDictWriter

from touitsu.core import catalog, migrate
from touitsu.core.mdxio import build_key_index, index_path_for, legacy_index_path_for


def _setup(tmp_path):
    data = tmp_path / "data"
    data.mkdir()
    root = tmp_path / "dicts"
    d = root / "迁移辞典"
    d.mkdir(parents=True)
    with open(d / "迁移辞典.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="M", description="").write(f)
    db = str(data / "catalog.db")
    rows = catalog.scan_catalog([str(root)], db)
    did = rows[0]["id"]
    # Simulate the legacy scan-root group + legacy index name.
    con = sqlite3.connect(db)
    con.execute("UPDATE dicts SET groups='[\"dicts\"]' WHERE id=?", (did,))
    con.commit()
    con.close()
    catalog.set_storage_version(db, 1)
    legacy = legacy_index_path_for(rows[0]["mdx_path"], data / "index")
    build_key_index(rows[0]["mdx_path"], legacy)
    return data, root, did


def test_migrate_apply_and_rollback(tmp_path):
    data, root, did = _setup(tmp_path)
    db = str(data / "catalog.db")
    plan = migrate.plan(data, [str(root)])
    assert plan["needs_migration"] is True
    assert not (data / "backups").exists()
    result = migrate.apply(data, [str(root)])
    assert result["ok"] is True
    assert catalog.get_storage_version(db) == 2
    row = catalog.list_dictionaries(db)[0]
    assert row["groups"] == ["dicts"]
    new_index = index_path_for(row["mdx_path"], data / "index")
    legacy = legacy_index_path_for(row["mdx_path"], data / "index")
    assert new_index.exists() and legacy.exists()
    assert (data / "backups").exists()
    migrate.rollback(data)
    assert not new_index.exists()
    assert legacy.exists()
    restored = catalog.list_dictionaries(db)[0]
    assert restored["groups"] == ["dicts"]
    assert catalog.get_storage_version(db) == 1
