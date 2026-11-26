import pytest
from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app, rewrite_html


@pytest.fixture()
def client(tmp_path):
    dicts_root = tmp_path / "dicts"
    d = dicts_root / "テスト辞典"
    d.mkdir(parents=True)
    entries = {
        "猫": "ねこ<br>cat",
        "引き上げる": "to raise",
        "リンク": '<a href="entry://猫">猫へ</a>',
    }
    with open(d / "テスト辞典.mdx", "wb") as f:
        MDictWriter(entries, title="T", description="").write(f)
    with open(d / "テスト辞典.mdd", "wb") as f:
        MDictWriter(
            {"\\audio\\neko.mp3": b"FAKE_MP3"}, title="r", description="", is_mdd=True
        ).write(f)
    (d / "テスト辞典.css").write_text("body{color:blue}", encoding="utf-8")
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(dicts_root)])
    return TestClient(app)


def test_dictionaries(client):
    rows = client.get("/api/dictionaries").json()
    assert len(rows) == 1
    assert rows[0]["name"] == "テスト辞典"
    assert rows[0]["mdd_path"] and rows[0]["css_path"]


def test_lookup(client):
    r = client.get("/api/lookup", params={"q": "猫"}).json()
    assert len(r["results"]) == 1
    assert "cat" in r["results"][0]["html"]
    assert '<link rel="stylesheet"' in r["results"][0]["html"]


def test_lookup_deinflect(client):
    r = client.get("/api/lookup", params={"q": "引き上げて"}).json()
    assert r["results"]
    assert r["results"][0]["matched_via"]["word"] == "引き上げる"


def test_lookup_entry_rewrite(client):
    r = client.get("/api/lookup", params={"q": "リンク"}).json()
    html = r["results"][0]["html"]
    assert 'data-entry="猫"' in html
    assert "entry://" not in html


def test_resource_mdd(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.get(f"/api/resource/{did}", params={"name": "audio/neko.mp3"})
    assert r.status_code == 200
    assert r.content == b"FAKE_MP3"
    assert r.headers["content-type"].startswith("audio/")


def test_resource_external_css(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.get(f"/api/resource/{did}", params={"name": "テスト辞典.css"})
    assert r.status_code == 200
    assert "color:blue" in r.text


def test_resource_missing(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.get(f"/api/resource/{did}", params={"name": "nope.bin"})
    assert r.status_code == 404


def test_disable_dictionary(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    client.post(f"/api/dictionaries/{did}", json={"enabled": False})
    r = client.get("/api/lookup", params={"q": "猫"}).json()
    assert r["results"] == []


def test_rewrite_sound():
    html = '<a href="sound://audio/x.mp3">play</a>'
    out = rewrite_html(html, "abc", None)
    assert "/api/resource/abc?name=audio%2Fx.mp3" in out
    assert "sound://" not in out


def test_tags_endpoint(client):
    reg = client.get("/api/tags").json()
    assert reg["ja_zh"]["label"] == "日中"
    assert "unknown" in reg


def test_set_tag_endpoint(client):
    r = client.post("/api/tags/ja_zh", json={"label": "日中辞典", "color": "#AA0000"})
    assert r.status_code == 200
    assert r.json()["label"] == "日中辞典"
    bad = client.post("/api/tags/ja_zh", json={"color": "red"})
    assert bad.status_code == 400


def test_lookup_tag_mode(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    client.post(f"/api/dictionaries/{did}", json={"tags": ["grammar", "pitch"]})
    any_r = client.get("/api/lookup", params={"q": "猫", "tags": "grammar,pitch", "tag_mode": "any"}).json()
    all_r = client.get("/api/lookup", params={"q": "猫", "tags": "grammar,pitch", "tag_mode": "all"}).json()
    none_r = client.get("/api/lookup", params={"q": "猫", "tags": "grammar,kanji", "tag_mode": "all"}).json()
    assert any_r["results"]
    assert all_r["results"]
    assert none_r["results"] == []


def test_lookup_match_mode(client):
    full = client.get("/api/lookup", params={"q": "猫", "mode": "full"}).json()
    assert full["results"][0]["key"] == "猫"
    pre = client.get("/api/lookup", params={"q": "引", "mode": "prefix"}).json()
    assert [r["key"] for r in pre["results"]] == ["引き上げる"]
    suf = client.get("/api/lookup", params={"q": "げる", "mode": "suffix"}).json()
    assert [r["key"] for r in suf["results"]] == ["引き上げる"]


def test_scan_import_api(client, tmp_path):
    new = tmp_path / "extra" / "新辞典"
    new.mkdir(parents=True)
    (new / "新辞典.mdx").write_bytes(b"")
    r = client.post("/api/scan", json={"path": str(tmp_path / "extra")})
    assert r.status_code == 200
    items = r.json()["items"]
    assert len(items) == 1 and items[0]["conflict"] is None
    imp = client.post("/api/import", json={"items": items}).json()
    assert imp["imported"] == 1
    names = [d["name"] for d in client.get("/api/dictionaries").json()]
    assert "新辞典" in names


def test_scan_missing_api(client, tmp_path):
    r = client.post("/api/scan", json={"path": str(tmp_path / "nope")})
    assert r.status_code == 400
    assert "目录不存在" in r.json()["detail"]


def test_batch_api(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.post("/api/dictionaries/batch", json={"ids": [did], "enabled": False})
    assert r.json()["updated"] == 1
    assert client.get("/api/dictionaries").json()[0]["enabled"] is False


def test_config_api(client, tmp_path):
    good = tmp_path / "good"
    good.mkdir()
    (good / "a.mdx").write_bytes(b"")
    ok = client.post("/api/config", json={"source_roots": [str(good)]})
    assert ok.status_code == 200
    bad = client.post("/api/config", json={"source_roots": [str(tmp_path / "missing")]})
    assert bad.status_code == 400


def test_readings_build_api(client):
    pytest.importorskip("fugashi")
    from pathlib import Path

    unidic = Path(__file__).resolve().parents[2] / "unidic-cwj-202512"
    if not unidic.is_dir():
        pytest.skip("UniDic not available")
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.post("/api/readings/build", json={"dict_id": did})
    assert r.status_code == 200
    assert r.json()["total_readings"] >= 1
    res = client.get("/api/lookup", params={"q": "ねこ"}).json()
    assert "猫" in {x["key"] for x in res["results"]}


def test_repair_api(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    diag = client.get(f"/api/repair/diagnose/{did}")
    assert diag.status_code == 200
    assert "findings" in diag.json()
    rep = client.post(f"/api/repair/{did}", json={"ops": ["fix_entry_links", "drop_empty"]})
    assert rep.status_code == 200
    assert rep.json()["entries_after"] >= 1
    bad = client.post(f"/api/repair/{did}", json={"ops": ["nope"]})
    assert bad.status_code == 400