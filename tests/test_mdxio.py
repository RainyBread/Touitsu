from touitsu.core.mdxio import (
    LazyMDict,
    build_key_index,
    ensure_key_index,
    index_path_for,
    legacy_index_path_for,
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


def test_index_path_uses_identity_not_stem(sample_mdx, index_dir):
    path = index_path_for(sample_mdx, index_dir)
    assert path.name != "sample.keys.db"
    assert path.name.endswith(".keys.db")


def test_legacy_index_is_copied_not_renamed(sample_mdx, index_dir):
    legacy = legacy_index_path_for(sample_mdx, index_dir)
    build_key_index(sample_mdx, legacy)
    current = ensure_key_index(sample_mdx, index_dir)
    assert current.exists()
    assert legacy.exists()  # rollback keeps the legacy file
    con = open_index(current)
    assert con.execute("SELECT COUNT(*) FROM keys").fetchone()[0] == 5
    con.close()


def test_gb18030_roundtrip(tmp_path):
    from mdict_utils.base.writemdict import MDictWriter

    p = tmp_path / "gb.mdx"
    with open(p, "wb") as f:
        MDictWriter({"猫": "ねこ cat"}, title="GB", description="", encoding="GBK").write(f)
    reader = LazyMDict(p)
    assert "cat" in reader.get_html("猫")[0]


def test_mdd_case_insensitive_resource(tmp_path):
    from mdict_utils.base.writemdict import MDictWriter

    p = tmp_path / "case.mdd"
    with open(p, "wb") as f:
        MDictWriter(
            {"\\PIC\\Cat.PNG": b"UPPER"},
            title="R", description="", is_mdd=True,
        ).write(f)
    assert LazyMDict(p).get_resource("pic/cat.png") == b"UPPER"


def test_rebuild_preserves_readings(sample_mdx, index_dir):
    import os
    import sqlite3

    db = ensure_key_index(sample_mdx, index_dir)
    con = sqlite3.connect(db)
    con.execute("CREATE TABLE readings(key TEXT PRIMARY KEY, reading_norm TEXT)")
    con.execute("INSERT INTO readings VALUES('猫','ねこ')")
    con.commit()
    con.close()
    st = sample_mdx.stat()
    os.utime(sample_mdx, (st.st_atime, st.st_mtime + 10))
    db2 = ensure_key_index(sample_mdx, index_dir)
    con = sqlite3.connect(db2)
    rows = list(con.execute("SELECT key, reading_norm FROM readings"))
    con.close()
    assert rows == [("猫", "ねこ")]

def test_v3_reverse_columns_and_upgrade(sample_mdx, index_dir):
    import sqlite3
    from touitsu.core.mdxio import upgrade_index_schema

    db = build_key_index(sample_mdx, index_dir / "v3.keys.db")
    con = sqlite3.connect(db["db_path"])
    cols = {r[1] for r in con.execute("PRAGMA table_info(keys)")}
    assert {"key_rev", "key_norm_rev"} <= cols
    assert con.execute("SELECT v FROM meta WHERE k='schema_version'").fetchone()[0] == "3"
    row = con.execute("SELECT key_rev FROM keys WHERE key='猫'").fetchone()[0]
    assert row == "猫"
    con.close()


def test_upgrade_old_schema_preserves_keys_and_readings(sample_mdx, index_dir):
    import sqlite3
    from touitsu.core.mdxio import upgrade_index_schema

    old = index_dir / "old.keys.db"
    con = sqlite3.connect(old)
    con.execute("CREATE TABLE keys(key TEXT, key_norm TEXT, idx INTEGER, PRIMARY KEY(key, idx))")
    con.execute("CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)")
    con.execute("INSERT INTO keys VALUES('猫','猫',0)")
    con.execute("INSERT INTO meta VALUES('schema_version','2')")
    con.execute("CREATE TABLE readings(key TEXT PRIMARY KEY, reading_norm TEXT)")
    con.execute("INSERT INTO readings VALUES('猫','ねこ')")
    con.commit(); con.close()
    upgrade_index_schema(old)
    con = sqlite3.connect(old)
    assert con.execute("SELECT key_rev FROM keys").fetchone()[0] == "猫"
    assert con.execute("SELECT reading_norm FROM readings").fetchone()[0] == "ねこ"
    assert con.execute("SELECT v FROM meta WHERE k='schema_version'").fetchone()[0] == "3"
    con.close()
