from touitsu.core.mdxio import (
    LazyMDict,
    build_key_index,
    ensure_key_index,
    index_path_for,
    open_index,
)


def test_lazy_reader_matches_full_scan(sample_mdx):
    reader = LazyMDict(sample_mdx)
    full = {
        k.decode("utf-8"): v.decode("utf-8").strip("\x00")
        for k, v in reader._md.items()
    }
    assert len(reader) == len(full)
    for key, html in full.items():
        assert reader.get_html(key) == [html]


def test_header_info(sample_mdx):
    info = LazyMDict(sample_mdx).header_info()
    assert info["title"] == "Sample"
    assert info["num_entries"] == 5


def test_missing_key(sample_mdx):
    assert LazyMDict(sample_mdx).get_html("存在しない") == []


def test_key_index_roundtrip(sample_mdx, index_dir):
    db = index_path_for(sample_mdx, index_dir)
    meta = build_key_index(sample_mdx, db)
    assert meta["num_entries"] == 5
    con = open_index(db)
    keys = {r["key"] for r in con.execute("SELECT key FROM keys")}
    assert keys == {"引き上げる", "ひきあげる", "猫", "ネコ", "テスト"}
    norms = {
        r["key_norm"] for r in con.execute("SELECT key_norm FROM keys")
    }
    assert "てすと" in norms
    assert "ねこ" in norms
    con.close()


def test_ensure_index_reuses_and_rebuilds(sample_mdx, index_dir):
    db1 = ensure_key_index(sample_mdx, index_dir)
    mtime1 = db1.stat().st_mtime_ns
    db2 = ensure_key_index(sample_mdx, index_dir)
    assert db2.stat().st_mtime_ns == mtime1
    import os
    st = sample_mdx.stat()
    os.utime(sample_mdx, (st.st_atime, st.st_mtime + 10))
    db3 = ensure_key_index(sample_mdx, index_dir)
    assert db3.stat().st_mtime_ns != mtime1


def test_mdd_random_access(sample_mdd):
    reader = LazyMDict(sample_mdd)
    assert reader.get_resource("audio/neko.mp3") == b"FAKE_MP3_BYTES"
    assert reader.get_resource("\\pic\\cat.png") == b"FAKE_PNG_BYTES"
    assert reader.get_resource("style.css") == b"body{color:red}"
    assert reader.get_resource("nope.bin") is None