import pytest

from touitsu.core.fsbrowse import list_dir, roots


def test_roots_are_absolute():
    rs = roots()
    assert rs
    assert all(r["path"] for r in rs)


def test_list_dir_lists_subdirs(tmp_path):
    (tmp_path / "a").mkdir()
    (tmp_path / "b").mkdir()
    (tmp_path / "file.txt").write_text("x", encoding="utf-8")
    out = list_dir(str(tmp_path))
    assert {d["name"] for d in out["dirs"]} == {"a", "b"}


def test_list_dir_missing(tmp_path):
    with pytest.raises(ValueError, match="目录不存在"):
        list_dir(str(tmp_path / "nope"))
