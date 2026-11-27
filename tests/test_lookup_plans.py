import sqlite3

from touitsu.core.lookup import _PREFIX_SQL, _SUFFIX_REV_SQL


def _db(tmp_path, rows=20000):
    p = tmp_path / "plan.keys.db"
    con = sqlite3.connect(p)
    con.execute(
        "CREATE TABLE keys(key TEXT, key_norm TEXT, idx INTEGER, "
        "key_rev TEXT, key_norm_rev TEXT, PRIMARY KEY(key, idx))"
    )
    data = []
    for i in range(rows):
        k = "語" + str(i).zfill(6)
        data.append((k, k, 0, k[::-1], k[::-1]))
    con.executemany("INSERT INTO keys VALUES(?,?,?,?,?)", data)
    con.execute("CREATE INDEX idx_keys_norm ON keys(key_norm)")
    con.execute("CREATE INDEX idx_keys_rev ON keys(key_rev)")
    con.execute("CREATE INDEX idx_keys_norm_rev ON keys(key_norm_rev)")
    con.commit()
    return con


def _plan(con, sql, params):
    return "\n".join(str(r[-1]) for r in con.execute("EXPLAIN QUERY PLAN " + sql, params))


def test_prefix_and_suffix_use_index_search(tmp_path):
    con = _db(tmp_path)
    try:
        p = _plan(con, _PREFIX_SQL, ("語0", "語0\U0010FFFF", "語0", "語0\U0010FFFF", 50))
        assert "SEARCH" in p and "SCAN keys" not in p
        s = _plan(
            con, _SUFFIX_REV_SQL,
            ("0語", "0語\U0010FFFF", "0語", "0語\U0010FFFF", 50),
        )
        assert "SEARCH" in s and "SCAN keys" not in s
    finally:
        con.close()


def test_prefix_and_suffix_rows_are_correct(tmp_path):
    con = _db(tmp_path, rows=200)
    try:
        keys = [r[0] for r in con.execute(
            _PREFIX_SQL, ("語00001", "語00001\U0010FFFF", "語00001", "語00001\U0010FFFF", 50)
        )]
        assert keys and all(k.startswith("語00001") for k in keys)
        rev = "000001"[::-1]
        keys2 = [r[0] for r in con.execute(
            _SUFFIX_REV_SQL, (rev, rev + "\U0010FFFF", rev, rev + "\U0010FFFF", 50)
        )]
        assert keys2 and all(k.endswith("000001") for k in keys2)
    finally:
        con.close()
