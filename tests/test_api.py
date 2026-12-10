import time

import pytest
from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app, html_to_snippet, peek_rank, rewrite_html, rewrite_css_urls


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
            {"\\audio\\neko.mp3": b"FAKE_MP3", "\\style.css": b"body{color:red}"},
            title="r", description="", is_mdd=True,
        ).write(f)
    (d / "テスト辞典.css").write_text("body{color:blue}", encoding="utf-8")
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(dicts_root)])
    return TestClient(app, client=("127.0.0.1", 12345))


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
    assert r["results"][0]["snippet"] == "ねこ cat"


def test_lookup_deinflect(client):
    r = client.get("/api/lookup", params={"q": "引き上げて"}).json()
    assert r["results"]
    assert r["results"][0]["matched_via"]["word"] == "引き上げる"


def test_lookup_entry_rewrite(client):
    r = client.get("/api/lookup", params={"q": "リンク"}).json()
    html = r["results"][0]["html"]
    assert 'data-entry="猫"' in html
    assert "entry://" not in html


def test_peek_returns_plain_first_hit(client):
    r = client.get("/api/peek", params={"q": "猫"}).json()
    assert r["found"] is True
    assert r["key"] == "猫"
    assert r["dict_name"] == "テスト辞典"
    assert "cat" in r["snippet"]
    assert "<" not in r["snippet"]
    assert r["default_dict_id"] == r["dict_id"]
    assert len(r["results"]) == 1
    assert r["results"][0]["dict_name"] == "テスト辞典"
    missing = client.get("/api/peek", params={"q": "存在しない"}).json()
    assert missing["found"] is False
    assert missing["snippet"] == ""
    assert missing["results"] == []


def test_peek_rank_prefers_learner_dictionaries():
    assert peek_rank(["ja_zh", "dual"]) < peek_rank(["ja_ja"])
    assert peek_rank(["ja_ja"]) < peek_rank(["kanji"])
    assert peek_rank(["kanji"]) < peek_rank(["grammar"])
    assert peek_rank(["grammar"]) < peek_rank(["thesaurus"])
    assert peek_rank(["thesaurus"]) < peek_rank(["pitch"])
    # An accent dictionary is still a pitch source even when tagged ja_ja.
    assert peek_rank(["pitch", "ja_ja"]) == peek_rank(["pitch"])
    assert peek_rank([]) > peek_rank(["pitch"])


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


def test_resource_mdd_css(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.get(f"/api/resource/{did}", params={"name": "style.css"})
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("text/css")
    assert "color:red" in r.text


def test_resource_missing(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.get(f"/api/resource/{did}", params={"name": "nope.bin"})
    assert r.status_code == 404


def test_resource_blocks_source_and_traversal(client):
    row = client.get("/api/dictionaries").json()[0]
    did = row["id"]
    assert client.get(f"/api/resource/{did}", params={"name": "テスト辞典.mdx"}).status_code == 404
    assert client.get(f"/api/resource/{did}", params={"name": "../テスト辞典.mdx"}).status_code == 404
    assert client.get(f"/api/resource/{did}", params={"name": "x.html"}).status_code == 404


def test_lookup_preserves_stylesheet_link(tmp_path):
    root = tmp_path / "dicts"
    d = root / "LinkDict"
    d.mkdir(parents=True)
    with open(d / "LinkDict.mdx", "wb") as f:
        MDictWriter(
            {"猫": '<link rel="stylesheet" href="style.css">cat'},
            title="L", description="",
        ).write(f)
    (d / "style.css").write_text("body{color:red}", encoding="utf-8")
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    client = TestClient(app, client=("127.0.0.1", 12345))
    row = client.get("/api/dictionaries").json()[0]
    html = client.get("/api/lookup", params={"q": "猫"}).json()["results"][0]["html"]
    assert f'/api/resource/{row["id"]}?name=style.css' in html
    assert html.count('rel="stylesheet"') == 1


def test_multi_volume_mdd_resource(tmp_path):
    root = tmp_path / "dicts"
    d = root / "VolDict"
    d.mkdir(parents=True)
    with open(d / "VolDict.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="V", description="").write(f)
    with open(d / "VolDict.mdd", "wb") as f:
        MDictWriter({"\\a.txt": b"one"}, title="v", description="", is_mdd=True).write(f)
    with open(d / "VolDict.1.mdd", "wb") as f:
        MDictWriter({"\\pic\\p.png": b"PNG"}, title="v", description="", is_mdd=True).write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    client = TestClient(app, client=("127.0.0.1", 12345))
    row = client.get("/api/dictionaries").json()[0]
    assert len(row["mdd_paths"]) == 2
    r = client.get(f'/api/resource/{row["id"]}', params={"name": "pic/p.png"})
    assert r.content == b"PNG"


def test_resource_security_headers_and_svg_csp(client):
    from pathlib import Path

    row = client.get("/api/dictionaries").json()[0]
    did = row["id"]
    (Path(row["dir"]) / "pic.svg").write_text("<svg xmlns='http://www.w3.org/2000/svg'></svg>", encoding="utf-8")
    r = client.get(f"/api/resource/{did}", params={"name": "pic.svg"})
    assert r.status_code == 200
    assert r.headers["x-content-type-options"] == "nosniff"
    assert "sandbox" in r.headers["content-security-policy"]
    assert r.headers["access-control-allow-origin"] == "*"


def test_disable_dictionary(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    client.post(f"/api/dictionaries/{did}", json={"enabled": False})
    r = client.get("/api/lookup", params={"q": "猫"}).json()
    assert r["results"] == []


def test_html_snippet_never_returns_markup():
    out = html_to_snippet('<img src=x onerror="evil()"><script>evil()</script>猫 &amp; 犬')
    assert "<" not in out
    assert "evil" not in out
    assert "猫 & 犬" in out


def test_rewrite_sound():
    html = '<a href="sound://audio/x.mp3">play</a>'
    out = rewrite_html(html, "abc", None)
    assert "/api/resource/abc?name=audio%2Fx.mp3" in out
    assert "sound://" not in out


def test_rewrite_css_urls_fonts():
    css = '@font-face{src:url("SourceHanSerifJP-Regular.otf")} body{background:url(pic/a.png)}'
    out = rewrite_css_urls(css, "abc")
    assert "/api/resource/abc?name=SourceHanSerifJP-Regular.otf" in out
    assert "/api/resource/abc?name=pic%2Fa.png" in out
    # absolute/data/protocol-relative urls untouched
    css2 = 'url(https://x/f.otf) url(data:font/woff;base64,AAA) url(//cdn/f.woff)'
    assert rewrite_css_urls(css2, "abc") == css2
    # @import without url() is rewritten too
    css3 = '@import "base.css";'
    assert "/api/resource/abc?name=base.css" in rewrite_css_urls(css3, "abc")


def test_rewrite_file_scheme_resources_to_mdd_members():
    html = (
        '<div class="anchored-image">'
        '<img src="file://images/0001_img_opt.jpeg" alt="0001_img.ai">'
        "</div>"
    )
    out = rewrite_html(html, "abc", None)
    assert "file:" not in out
    assert "/api/resource/abc?name=images%2F0001_img_opt.jpeg" in out

    css = 'body{background:url("file://images/bg.png")}'
    css_out = rewrite_css_urls(css, "abc")
    assert "file:" not in css_out
    assert "/api/resource/abc?name=images%2Fbg.png" in css_out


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


def test_lookup_tag_union_not_intersection(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    client.post(f"/api/dictionaries/{did}", json={"tags": ["grammar", "pitch"]})
    any_r = client.get("/api/lookup", params={"q": "猫", "tags": "grammar,pitch", "tag_mode": "any"}).json()
    # Deprecated 'all' is an alias for union, not a word-in-every-dictionary filter.
    all_r = client.get("/api/lookup", params={"q": "猫", "tags": "grammar,pitch", "tag_mode": "all"}).json()
    none_r = client.get("/api/lookup", params={"q": "猫", "tags": "kanji,thesaurus", "tag_mode": "all"}).json()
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
    imp = client.post(
        "/api/import", json={"folder": str(tmp_path / "extra"), "ids": [items[0]["id"]]}
    ).json()
    assert imp["imported"] == 1
    names = [d["name"] for d in client.get("/api/dictionaries").json()]
    assert "新辞典" in names


def test_scan_missing_api(client, tmp_path):
    r = client.post("/api/scan", json={"path": str(tmp_path / "nope")})
    assert r.status_code == 400
    assert "目录不存在" in r.json()["detail"]


def test_delete_archive_and_restore_api(client):
    from pathlib import Path

    row = client.get("/api/dictionaries").json()[0]
    did = row["id"]
    r = client.post("/api/dictionaries/delete", json={"ids": [did]})
    assert r.status_code == 200
    assert r.json()["deleted"] == 1
    assert Path(row["mdx_path"]).exists()
    assert client.get("/api/dictionaries").json() == []
    removed = client.get("/api/dictionaries/removed").json()
    assert removed and removed[0]["archived"] is True
    assert client.post("/api/dictionaries/restore", json={"ids": [did]}).status_code == 200
    assert client.get("/api/dictionaries").json()[0]["id"] == did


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


def test_setup_and_index_status(client):
    status = client.get("/api/setup/status").json()
    assert status["dictionaries"]["total"] == 1
    assert status["dictionaries"]["available"] == 1
    assert "unidic" in status and "frequency" in status
    idx = client.get("/api/index/status").json()
    assert idx[0]["dict_id"] == client.get("/api/dictionaries").json()[0]["id"]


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

def test_lookup_selection_trim_fallback(tmp_path, monkeypatch):
    from touitsu.api import server as server_mod
    from touitsu.core import readings

    root = tmp_path / "dicts"
    d = root / "S"
    d.mkdir(parents=True)
    with open(d / "S.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="S", description="").write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    client = TestClient(app, client=("127.0.0.1", 12345))
    monkeypatch.setattr(
        readings, "short_units",
        lambda text, **kw: (["猫", "が", "好き"], True),
    )
    r = client.get("/api/lookup", params={"q": "猫が好き", "trim": "true"}).json()
    assert r["used_query"] == "猫"
    assert r["results"]
    assert r["token_source"] == "unidic"


def test_lookup_union_across_dictionaries(tmp_path):
    root = tmp_path / "dicts"
    for name, entries, tags in [
        ("A", {"猫": "cat"}, ["grammar"]),
        ("B", {"犬": "dog"}, ["pitch"]),
    ]:
        d = root / name
        d.mkdir(parents=True)
        with open(d / f"{name}.mdx", "wb") as f:
            MDictWriter(entries, title=name, description="").write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    client = TestClient(app, client=("127.0.0.1", 12345))
    rows = client.get("/api/dictionaries").json()
    by_name = {r["name"]: r["id"] for r in rows}
    client.post(f"/api/dictionaries/{by_name['A']}", json={"tags": ["grammar"]})
    client.post(f"/api/dictionaries/{by_name['B']}", json={"tags": ["pitch"]})
    # A word present only in A must still be returned when both tags are chosen.
    r = client.get("/api/lookup", params={
        "q": "猫", "tags": "grammar,pitch", "tag_mode": "any",
    }).json()
    assert any(x["dict_name"] == "A" for x in r["results"])
    r2 = client.get("/api/lookup", params={
        "q": "犬", "tags": "grammar,pitch", "tag_mode": "any",
    }).json()
    assert any(x["dict_name"] == "B" for x in r2["results"])


def test_corpus_import_job_and_status(client, tmp_path):
    corpus = tmp_path / "corpus.tsv"
    corpus.write_text("word\tcount\trank\n猫\t100\t1\n", encoding="utf-8")
    started = client.post("/api/jobs/frequency/import", json={"path": str(corpus)})
    assert started.status_code == 200
    job_id = started.json()["job_id"]
    for _ in range(200):
        job = client.get(f"/api/jobs/{job_id}").json()
        if job["state"] in ("done", "error"):
            break
        time.sleep(0.02)
    assert job["state"] == "done"
    status = client.get("/api/corpus/status").json()
    assert status["built"] is True
    assert status["words"] == 1


def test_pitch_guard_blocks_cross_site(client):
    r = client.get(
        "/api/pitch", params={"q": "猫"}, headers={"Sec-Fetch-Site": "cross-site"}
    )
    assert r.status_code == 403


def test_pitch_guard_allows_extension_service_worker(client):
    # Chromium extension service-worker requests send Sec-Fetch-Site: none;
    # the Edge content script must never fetch this endpoint directly.
    r = client.get(
        "/api/pitch", params={"q": "猫"}, headers={"Sec-Fetch-Site": "none"}
    )
    assert r.status_code == 200
    assert "morphemes" in r.json()


def test_pitch_guard_ignores_forged_client_header(client):
    r = client.get(
        "/api/pitch",
        params={"q": "猫"},
        headers={
            "Sec-Fetch-Site": "cross-site",
            "X-Touitsu-Client": "edge-extension",
        },
    )
    assert r.status_code == 403


def test_lookup_guard_blocks_cross_site(client):
    r = client.get(
        "/api/lookup", params={"q": "猫"}, headers={"Sec-Fetch-Site": "cross-site"}
    )
    assert r.status_code == 403


def test_peek_is_not_heavy_guarded(client):
    # The Edge extension peeks through the service worker; keep this endpoint
    # out of the heavy-GET guard so a future change cannot silently break it.
    r = client.get(
        "/api/peek", params={"q": "猫"}, headers={"Sec-Fetch-Site": "cross-site"}
    )
    assert r.status_code == 200


def test_suggest_orders_deinflections_by_coverage(tmp_path):
    root = tmp_path / "dicts"
    root.mkdir()
    forms = ["食べた", "食べます", "食べなかった", "食べさせられなかった"]
    for i in range(7):
        d = root / f"D{i}"
        d.mkdir()
        with open(d / f"D{i}.mdx", "wb") as f:
            MDictWriter({"食べる": "eat"}, title=f"D{i}", description="").write(f)
    d = root / "Rare"
    d.mkdir()
    with open(d / "Rare.mdx", "wb") as f:
        MDictWriter(
            {"食べる": "eat", "食ぶ": "rare"}, title="Rare", description=""
        ).write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    client = TestClient(app, client=("127.0.0.1", 12345))
    for query in forms:
        items = client.get("/api/suggest", params={"q": query}).json()["items"]
        deinflected = [item for item in items if item["kind"] == "deinflect"]
        assert deinflected, query
        assert deinflected[0]["key"] == "食べる", (query, deinflected[:5])
        assert deinflected[0]["dict_count"] == 8
    # Direct Enter (no suggestion click) must also resolve the base lemma in
    # every dictionary, not a longer derived form that happens to exist.
    lookup = client.get(
        "/api/lookup", params={"q": "食べさせられなかった"}
    ).json()
    assert len(lookup["results"]) == 8
    assert all(r["key"] == "食べる" for r in lookup["results"])


def test_setup_status_auto_backend_is_not_a_fallback(client, monkeypatch):
    from touitsu.api import server as server_mod

    monkeypatch.setattr(
        server_mod.tokenizer,
        "available_backends",
        lambda: {"fugashi": True, "mecab": False},
    )
    st = client.get("/api/setup/status").json()
    assert st["unidic"]["backend"] == "fugashi"
    assert st["unidic"]["configured_backend"] == "auto"
    assert st["unidic"]["fallback_used"] is False
