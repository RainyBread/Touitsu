from mdict_utils.base.writemdict import MDictWriter

from touitsu.core import catalog
from touitsu.core.agent import list_entries


def test_list_entries_source_anchor_and_prefix(tmp_path):
    root = tmp_path / "dicts"
    d = root / "Grammar"
    d.mkdir(parents=True)
    with open(d / "Grammar.mdx", "wb") as f:
        MDictWriter(
            {
                "N1文法": "N1 grammar entry",
                "N2文法": "N2 grammar entry",
                "猫": "cat",
            },
            title="Grammar", description="",
        ).write(f)
    db = str(tmp_path / "catalog.db")
    catalog.scan_catalog([str(root)], db)
    row = catalog.list_dictionaries(db)[0]
    catalog.update_dictionary(db, row["id"], tags=["grammar"])
    result = list_entries(db, str(tmp_path / "index"), tags="grammar", prefix="N", limit=10)
    assert result["total"] == 2
    assert result["entries"][0]["key"].startswith("N")
    assert result["entries"][0]["source_anchor"] == f"{row['id']}:{result['entries'][0]['key']}"
    assert "grammar entry" in result["entries"][0]["first_sense"]


def test_list_entries_filters_by_dictionary(tmp_path):
    root = tmp_path / "dicts"
    for name, entries in [
        ("A", {"猫": "cat"}),
        ("B", {"犬": "dog"}),
    ]:
        d = root / name
        d.mkdir(parents=True)
        with open(d / f"{name}.mdx", "wb") as f:
            MDictWriter(entries, title=name, description="").write(f)
    db = str(tmp_path / "catalog.db")
    catalog.scan_catalog([str(root)], db)
    rows = catalog.list_dictionaries(db)
    result = list_entries(db, str(tmp_path / "index"), dicts=rows[0]["id"], limit=10)
    assert result["total"] == 1
    assert result["entries"][0]["dict_id"] == rows[0]["id"]
