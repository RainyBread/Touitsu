import pytest
from pathlib import Path
from mdict_utils.base.writemdict import MDictWriter

from touitsu.core.repair import (
    diagnose_dictionary,
    diagnose_entries,
    drop_empty,
    fix_entry_links,
    load_entries,
    repair_dictionary,
    verify_repair,
)


@pytest.fixture()
def broken_mdx(tmp_path):
    entries = {
        "001-01": "@@@LINK=001 分类A",
        "001 分类A": '<a href="entry://001 分类A">self</a> real content',
        "猫": '<a href="entry://不存在">dead</a> cat',
        "空": "   ",
    }
    p = tmp_path / "broken.mdx"
    with open(p, "wb") as f:
        MDictWriter(entries, title="Broken", description="").write(f)
    return p


def test_diagnose(broken_mdx):
    report = diagnose_dictionary(str(broken_mdx))
    findings = {f["id"]: f for f in report["findings"]}
    assert report["total_entries"] == 4
    assert findings["entry_links_with_spaces"]["count"] == 1
    assert findings["dead_entry_links"]["count"] == 1
    assert findings["empty_entries"]["count"] == 1


def test_fix_entry_links_aliases(broken_mdx):
    entries = load_entries(str(broken_mdx))
    fixed, stats = fix_entry_links(entries)
    assert stats["rewritten"] == 1
    assert 'href="entry://001-01"' in fixed["001 分类A"]
    assert stats["unresolved"] == 1  # 不存在 stays


def test_drop_empty(broken_mdx):
    entries = load_entries(str(broken_mdx))
    out, stats = drop_empty(entries)
    assert stats["removed"] == 1
    assert "空" not in out


def test_repair_repack_and_verify(broken_mdx, tmp_path):
    out_dir = tmp_path / "repair"
    result = repair_dictionary(str(broken_mdx), ["fix_entry_links", "drop_empty"], str(out_dir))
    assert result["entries_before"] == 4
    assert result["entries_after"] == 3
    after = {f["id"]: f["count"] for f in result["after"]["findings"]}
    assert after["entry_links_with_spaces"] == 0
    assert after["empty_entries"] == 0
    # source untouched
    assert diagnose_dictionary(str(broken_mdx))["total_entries"] == 4
    # verify reopened repaired file
    v = verify_repair(result["output_path"])
    assert v["total_entries"] == 3
    assert Path(result["output_path"]).exists()


def test_unknown_op_raises(broken_mdx, tmp_path):
    with pytest.raises(ValueError, match="未知修复算子"):
        repair_dictionary(str(broken_mdx), ["nope"], str(tmp_path / "r"))

def test_fix_entry_links_trims_whitespace_even_when_target_missing(tmp_path):
    p = tmp_path / "space.mdx"
    with open(p, "wb") as f:
        MDictWriter(
            {"壊れ": '<a href="entry:// 存在しない ">x</a> content'},
            title="S", description="",
        ).write(f)
    entries = load_entries(str(p))
    fixed, stats = fix_entry_links(entries)
    assert 'href="entry://存在しない"' in fixed["壊れ"]
    assert stats["rewritten"] == 1
    assert stats["unresolved"] == 1
