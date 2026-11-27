import sqlite3

from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app


def _client(tmp_path):
    root = tmp_path / "dicts"
    d = root / "S"
    d.mkdir(parents=True)
    entries = {
        "猫": "cat",
        "ねこ": "kana",
        "食べる": "eat",
        "書く": "write",
        "学生": "student",
    }
    with open(d / "S.mdx", "wb") as f:
        MDictWriter(entries, title="S", description="").write(f)
    (d / "S.css").write_text("body{}", encoding="utf-8")
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    return TestClient(app, client=("127.0.0.1", 12345)), tmp_path / "data" / "index"


def _add_reading(index_dir, mdx_name, key, reading):
    # Locate the single index DB and add a reading row.
    path = next(index_dir.glob("*.keys.db"))
    con = sqlite3.connect(path)
    con.execute("CREATE TABLE IF NOT EXISTS readings(key TEXT PRIMARY KEY, reading_norm TEXT)")
    con.execute("INSERT OR REPLACE INTO readings VALUES(?,?)", (key, reading))
    con.commit()
    con.close()


def test_suggest_exact_prefix_and_total(tmp_path):
    client, _ = _client(tmp_path)
    r = client.get("/api/suggest", params={"q": "猫"}).json()
    assert r["items"][0]["key"] == "猫"
    assert r["items"][0]["kind"] == "exact"
    assert r["total_enabled"] == 1
    assert r["items"][0]["dict_count"] == 1
    pref = client.get("/api/suggest", params={"q": "書"}).json()
    assert any(i["key"] == "書く" and i["kind"] == "prefix" for i in pref["items"])


def test_suggest_deinflect(tmp_path):
    client, _ = _client(tmp_path)
    r = client.get("/api/suggest", params={"q": "食べました"}).json()
    item = next(i for i in r["items"] if i["key"] == "食べる")
    assert item["kind"] == "deinflect"
    assert item["trace"]


def test_suggest_reading(tmp_path):
    client, index_dir = _client(tmp_path)
    client.get("/api/suggest", params={"q": "猫"})  # ensure the key index exists
    _add_reading(index_dir, "S", "猫", "ねこ")
    r = client.get("/api/suggest", params={"q": "ねこ"}).json()
    assert any(i["key"] == "猫" and i["kind"] == "reading" for i in r["items"])


def test_suggest_long_causative_passive_reaches_dictionary_form(tmp_path):
    client, _ = _client(tmp_path)
    r = client.get("/api/suggest", params={"q": "食べさせられなかった"}).json()
    item = next(i for i in r["items"] if i["key"] == "食べる")
    assert item["kind"] == "deinflect"
    assert item["trace"]
