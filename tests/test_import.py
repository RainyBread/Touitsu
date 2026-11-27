import sqlite3

import pytest

from touitsu.core.catalog import (
    batch_toggle,
    import_dictionaries,
    list_dictionaries,
    scan_folder,
    set_priority,
)


@pytest.fixture()
def tree(tmp_path):
    root = tmp_path / "newdicts"
    for name in ["NHK日本語発音アクセント辞書", "日本語文型辞典", "猫辞典"]:
        d = root / name
        d.mkdir(parents=True)
        (d / f"{name}.mdx").write_bytes(b"")
        (d / f"{name}.mdd").write_bytes(b"")
    return root


def test_scan_missing_dir(tmp_path):
    with pytest.raises(ValueError, match="目录不存在"):
        scan_folder(str(tmp_path / "nope"))


def test_scan_no_mdx(tmp_path):
    empty = tmp_path / "empty"
    empty.mkdir()
    with pytest.raises(ValueError, match="未发现"):
        scan_folder(str(empty))


def test_scan_preview_no_register(tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    preview = scan_folder(str(tree), db)
    assert preview["count"] == 3
    assert all(i["conflict"] is None for i in preview["items"])
    assert list_dictionaries(db) == []  # preview does not register


def test_import_then_conflict(tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    items = scan_folder(str(tree), db)["items"]
    res = import_dictionaries(db, items)
    assert res["imported"] == 3
    assert len(list_dictionaries(db)) == 3
    # rescan marks duplicates
    preview2 = scan_folder(str(tree), db)
    assert all(i["conflict"] == "duplicate" for i in preview2["items"])
    # default skip
    res2 = import_dictionaries(db, preview2["items"])
    assert res2["skipped"] == 3 and res2["imported"] == 0
    # overwrite
    res3 = import_dictionaries(db, preview2["items"], conflict="overwrite")
    assert res3["overwritten"] == 3


def test_import_name_clash_coexist(tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    items = scan_folder(str(tree), db)["items"]
    import_dictionaries(db, items)
    # a different folder with same dictionary name
    other = tmp_path / "other" / "猫辞典"
    other.mkdir(parents=True)
    (other / "猫辞典.mdx").write_bytes(b"")
    clash = scan_folder(str(tmp_path / "other"), db)["items"]
    assert clash[0]["conflict"] == "name_clash"
    res = import_dictionaries(db, clash, conflict="coexist")
    assert res["imported"] == 1
    names = [d["name"] for d in list_dictionaries(db)]
    assert "猫辞典 (2)" in names


def test_batch_toggle_and_priority(tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    items = scan_folder(str(tree), db)["items"]
    import_dictionaries(db, items)
    dicts = list_dictionaries(db)
    ids = [d["id"] for d in dicts]
    assert batch_toggle(db, ids[:2], False)["updated"] == 2
    after = {d["id"]: d["enabled"] for d in list_dictionaries(db)}
    assert after[ids[0]] is False and after[ids[2]] is True
    set_priority(db, list(reversed(ids)))
    ordered = sorted(list_dictionaries(db), key=lambda d: d["priority"])
    assert [d["id"] for d in ordered] == list(reversed(ids))


def test_priority_migration(tmp_path):
    db = tmp_path / "old.db"
    con = sqlite3.connect(db)
    con.execute(
        "CREATE TABLE dicts(id TEXT PRIMARY KEY, name TEXT, dir TEXT, mdx_path TEXT, "
        "mdd_path TEXT, css_path TEXT, tags TEXT, groups TEXT, "
        "enabled INTEGER DEFAULT 1, user_modified INTEGER DEFAULT 0)"
    )
    con.execute(
        "INSERT INTO dicts VALUES('x','旧词典','d','p',NULL,NULL,'[\"other\"]','[\"g\"]',1,0)"
    )
    con.commit()
    con.close()
    rows = list_dictionaries(str(db))
    assert rows[0]["priority"] is not None

def test_priority_rejects_duplicate_ids(tmp_path):
    from touitsu.core.catalog import set_priority
    from touitsu.core.catalog import list_dictionaries
    from touitsu.core.catalog import scan_catalog

    root = tmp_path / "dicts"
    root.mkdir()
    (root / "a.mdx").write_bytes(b"")
    (root / "b.mdx").write_bytes(b"")
    db = str(tmp_path / "catalog.db")
    scan_catalog([str(root)], db)
    ids = [d["id"] for d in list_dictionaries(db)]
    try:
        set_priority(db, [ids[0], ids[0]])
        assert False, "duplicate ids should fail"
    except ValueError:
        pass
    assert set_priority(db, list(reversed(ids)))["updated"] == len(ids)
