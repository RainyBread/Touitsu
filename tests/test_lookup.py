from touitsu.core.lookup import (
    dictionary_info,
    get_resource,
    lookup_by_mode,
    lookup_exact,
    lookup_prefix,
    lookup_suffix,
)


def test_lookup_exact_kanji(sample_mdx, index_dir):
    res = lookup_exact(str(sample_mdx), "猫", str(index_dir))
    assert len(res) == 1
    assert res[0]["key"] == "猫"
    assert "cat" in res[0]["html"]


def test_lookup_exact_normalized(sample_mdx, index_dir):
    res = lookup_exact(str(sample_mdx), "ねこ", str(index_dir))
    keys = {r["key"] for r in res}
    assert keys == {"ネコ"}
    res2 = lookup_exact(str(sample_mdx), "テスト", str(index_dir))
    assert res2[0]["key"] == "テスト"
    res3 = lookup_exact(str(sample_mdx), "てすと", str(index_dir))
    assert res3[0]["key"] == "テスト"


def test_lookup_prefix(sample_mdx, index_dir):
    keys = lookup_prefix(str(sample_mdx), "ひき", str(index_dir))
    assert set(keys) == {"ひきあげる"}
    keys2 = lookup_prefix(str(sample_mdx), "引き", str(index_dir))
    assert set(keys2) == {"引き上げる"}


def test_lookup_miss(sample_mdx, index_dir):
    assert lookup_exact(str(sample_mdx), "犬", str(index_dir)) == []


def test_dictionary_info_op(sample_mdx):
    assert dictionary_info(str(sample_mdx))["title"] == "Sample"


def test_get_resource_op(sample_mdd):
    assert get_resource(str(sample_mdd), "audio/neko.mp3") == b"FAKE_MP3_BYTES"


def test_redirect_link(tmp_path, index_dir):
    from mdict_utils.base.writemdict import MDictWriter

    p = tmp_path / "redirect.mdx"
    entries = {"猫": "@@@LINK=ねこ", "ねこ": "real content<br>cat"}
    with open(p, "wb") as f:
        MDictWriter(entries, title="R", description="").write(f)
    res = lookup_exact(str(p), "猫", str(index_dir))
    assert len(res) == 1
    assert "real content" in res[0]["html"]
    assert "@@@LINK" not in res[0]["html"]


def test_lookup_suffix(sample_mdx, index_dir):
    assert set(lookup_suffix(str(sample_mdx), "げる", str(index_dir))) == {
        "引き上げる",
        "ひきあげる",
    }
    assert set(lookup_suffix(str(sample_mdx), "こ", str(index_dir))) == {"ネコ"}


def test_lookup_by_mode(sample_mdx, index_dir):
    full = lookup_by_mode(str(sample_mdx), "猫", str(index_dir), "full")
    assert full[0]["key"] == "猫"
    pre = lookup_by_mode(str(sample_mdx), "テ", str(index_dir), "prefix")
    assert [r["key"] for r in pre] == ["テスト"]
    suf = lookup_by_mode(str(sample_mdx), "げる", str(index_dir), "suffix")
    assert {r["key"] for r in suf} == {"引き上げる", "ひきあげる"}
    assert any("to raise" in r["html"] for r in suf)