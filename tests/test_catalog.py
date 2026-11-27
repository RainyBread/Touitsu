import pytest

from touitsu.core.catalog import (
    allow_rediscover,
    delete_dictionaries,
    infer_tags,
    list_dictionaries,
    list_removed,
    restore_dictionaries,
    scan_catalog,
    tags_match,
    update_dictionary,
)


def test_tags_match_union_semantics():
    assert tags_match(["grammar", "pitch"], [], "any") is True
    assert tags_match(["grammar"], ["grammar", "pitch"], "any") is True
    # 'all' is a deprecated alias: a dictionary with any wanted tag matches.
    assert tags_match(["grammar"], ["grammar", "pitch"], "all") is True
    assert tags_match(["grammar", "pitch"], ["grammar", "pitch"], "all") is True
    assert tags_match(["other"], ["grammar"], "any") is False


@pytest.fixture()
def dict_tree(tmp_path):
    root = tmp_path / "mdicts"
    for name in [
        "NHK日本語発音アクセント辞書",
        "日本語大シソーラス第2版",
        "大修館 明鏡国語辞典",
        "日本語文型辞典 三语版",
        "小学館 中日辞典 第3版",
        "吉林教育出版社 日汉双解词典",
        "三省堂 漢辞海",
        "語源由来辞典",
        "何かの辞典",
    ]:
        d = root / name
        d.mkdir(parents=True)
        (d / f"{name}.mdx").write_bytes(b"")
        (d / f"{name}.mdd").write_bytes(b"")
    return root


def test_infer_tags():
    assert infer_tags("NHK日本語発音アクセント辞書") == ["pitch"]
    assert "thesaurus" in infer_tags("日本語大シソーラス第2版")
    assert "ja_ja" in infer_tags("大修館 明鏡国語辞典")
    assert "grammar" in infer_tags("日本語文型辞典 三语版")
    assert "zh_ja" in infer_tags("小学館 中日辞典 第3版")
    tags = infer_tags("吉林教育出版社 日汉双解词典")
    assert {"ja_zh", "dual"} <= set(tags)
    assert infer_tags("何かの辞典") == ["other"]


def test_scan_and_list(dict_tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(dict_tree)], db)
    assert len(rows) == 9
    assert all(r["mdd_path"] for r in rows)
    assert all(r["groups"] == [r["dir"].split("\\")[-1].split("/")[-1]] for r in rows)
    assert list_dictionaries(db) == rows


def test_update_preserved_on_rescan(dict_tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(dict_tree)], db)
    target = next(r for r in rows if "アクセント" in r["name"])
    update_dictionary(db, target["id"], tags=["pitch", "favorite"], enabled=False)
    rows2 = scan_catalog([str(dict_tree)], db)
    again = next(r for r in rows2 if r["id"] == target["id"])
    assert again["tags"] == ["pitch", "favorite"]
    assert again["enabled"] is False
    assert again["user_modified"] is True


def test_update_missing(dict_tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    scan_catalog([str(dict_tree)], db)
    with pytest.raises(KeyError):
        update_dictionary(db, "nonexistent")


def test_delete_archive_tombstone_restore(dict_tree, tmp_path):
    from pathlib import Path

    db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(dict_tree)], db)
    target = rows[0]
    update_dictionary(db, target["id"], tags=["grammar"], groups=["自定义组"])
    res = delete_dictionaries(db, [target["id"]])
    assert res["deleted"] == 1
    assert Path(target["mdx_path"]).exists()  # source untouched
    assert target["id"] not in {r["id"] for r in list_dictionaries(db)}
    # Startup/rescan must not resurrect a removed dictionary.
    scan_catalog([str(dict_tree)], db)
    assert target["id"] not in {r["id"] for r in list_dictionaries(db)}
    removed = list_removed(db)
    assert removed and removed[0]["archived"] is True
    restore_dictionaries(db, [target["id"]])
    restored = next(r for r in list_dictionaries(db) if r["id"] == target["id"])
    assert restored["tags"] == ["grammar"]
    assert restored["groups"] == ["自定义组"]


def test_hard_delete_keeps_tombstone_until_rediscover(dict_tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(dict_tree)], db)
    did = rows[0]["id"]
    delete_dictionaries(db, [did], hard=True)
    scan_catalog([str(dict_tree)], db)
    assert did not in {r["id"] for r in list_dictionaries(db)}
    allow_rediscover(db, [did])
    scan_catalog([str(dict_tree)], db)
    assert did in {r["id"] for r in list_dictionaries(db)}


def test_multi_css_and_mdd_volumes(dict_tree, tmp_path):
    db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(dict_tree)], db)
    target = rows[0]
    folder = target["dir"]
    from pathlib import Path

    Path(folder, "base.css").write_text("body{}", encoding="utf-8")
    Path(folder, "extra.css").write_text("body{}", encoding="utf-8")
    Path(folder, Path(target["mdx_path"]).stem + ".1.mdd").write_bytes(b"")
    rows2 = scan_catalog([str(dict_tree)], db)
    again = next(r for r in rows2 if r["id"] == target["id"])
    assert len(again["css_paths"]) >= 2
    assert len(again["mdd_paths"]) >= 2
    assert again["groups"] == [Path(folder).name]