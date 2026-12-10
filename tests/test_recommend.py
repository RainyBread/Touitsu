from __future__ import annotations

import sqlite3
import time

from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app
from touitsu.core import recommend
from touitsu.core.mdxio import ensure_key_index


def _write_thesaurus(path):
    path.mkdir(parents=True, exist_ok=True)
    animal_targets = ["生物", "鉱物", "食物", "動物園", "風物", "森林"]
    plant_targets = ["樹木", "花びら", "草花", "枝葉", "葉っぱ", "山林"]
    feeling_targets = ["物悲しい", "心苦しい", "哀しい", "やるせない", "悲しい", "切なげ"]
    entries = {
        "動物": " / ".join(
            f'<a href="entry://{t}">{t}</a>' for t in animal_targets
        ),
        "植物": " / ".join(
            f'<a href="entry://{t}">{t}</a>' for t in plant_targets
        ),
        "切ない": " / ".join(
            f'<a href="entry://{t}">{t}</a>' for t in feeling_targets
        ),
    }
    for word in animal_targets + plant_targets + feeling_targets:
        entries.setdefault(word, word + " の説明")
    with open(path / "類語辞典.mdx", "wb") as f:
        MDictWriter(entries, title="類語辞典", description="").write(f)


def _add_reading(data_dir, word, reading):
    dicts = recommend._enabled_dicts(data_dir / "catalog.db")
    th = next(d for d in dicts if "thesaurus" in (d.get("tags") or []))
    db = ensure_key_index(th["mdx_path"], str(data_dir / "index"))
    con = sqlite3.connect(db)
    try:
        con.execute(
            "CREATE TABLE IF NOT EXISTS readings("
            "key TEXT PRIMARY KEY, reading_norm TEXT)"
        )
        con.execute(
            "INSERT OR REPLACE INTO readings(key, reading_norm) VALUES(?, ?)",
            (word, reading),
        )
        con.commit()
    finally:
        con.close()


def _make_app(tmp_path):
    root = tmp_path / "dicts"
    _write_thesaurus(root / "類語辞典")
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    client = TestClient(app, client=("127.0.0.1", 12345))
    assert client.get("/api/dictionaries").json()
    return app, client, tmp_path / "data"


def test_build_pool_and_select_two_clusters(tmp_path):
    app, client, data_dir = _make_app(tmp_path)
    stats = recommend.build_pool(
        data_dir, data_dir / "index", data_dir / "catalog.db"
    )
    assert stats["seeds"] >= 2
    assert stats["relations"] >= 10
    status = recommend.pool_status(
        recommend.db_path(data_dir),
        recommend.dict_signature(data_dir / "catalog.db", data_dir / "index", data_dir),
    )
    assert status["ready"] is True
    assert status["stale"] is False
    assert recommend.pool_status(recommend.db_path(data_dir), "outdated")["stale"] is True

    first = recommend.select_today(recommend.db_path(data_dir), "2026-12-03", 0, "")
    again = recommend.select_today(recommend.db_path(data_dir), "2026-12-03", 0, "")
    assert first == again
    assert len(first["clusters"]) == 2
    assert [len(c["words"]) for c in first["clusters"]] == [5, 5]
    words = [w["word"] for c in first["clusters"] for w in c["words"]]
    assert len(words) == len(set(words)) == 10
    assert {w["kind"] for c in first["clusters"] for w in c["words"]} <= {
        "thesaurus", "compound",
    }

    other = recommend.select_today(recommend.db_path(data_dir), "2026-12-03", 1, "")
    assert other["rotation"] == 1
    assert other["clusters"]


def test_recommend_api_status_today_and_job(tmp_path):
    app, client, data_dir = _make_app(tmp_path)
    status = client.get("/api/recommend/status").json()
    assert status["ready"] is False

    started = client.post("/api/jobs/recommend")
    assert started.status_code == 200
    job_id = started.json()["job_id"]
    deadline = time.time() + 10
    state = None
    while time.time() < deadline:
        state = client.get(f"/api/jobs/{job_id}").json()
        if state["state"] in ("done", "error", "cancelled"):
            break
        time.sleep(0.05)
    assert state["state"] == "done", state

    status = client.get("/api/recommend/status").json()
    assert status["ready"] is True
    today = client.get(
        "/api/recommend/today",
        params={"day": "2026-12-03", "rotation": 0, "familiar": ""},
    )
    assert today.status_code == 200
    data = today.json()
    assert data["ready"] is True
    assert len(data["clusters"]) == 2
    assert all(len(c["words"]) == 5 for c in data["clusters"])
    assert data["stale"] is False
    for cluster in data["clusters"]:
        for word in cluster["words"]:
            assert "morphemes" in word
            assert word["reading"] is None or isinstance(word["reading"], str)

    explore = client.get(
        "/api/recommend/explore",
        params={"offset": 0, "limit": 1, "type": "", "q": ""},
    )
    assert explore.status_code == 200
    exp = explore.json()
    assert exp["ready"] is True
    assert exp["total"] >= 2
    assert len(exp["rows"]) == 1
    assert len(exp["rows"][0]["words"]) >= 5
    assert "morphemes" in exp["rows"][0]["words"][0]
    filtered = client.get(
        "/api/recommend/explore",
        params={"type": exp["rows"][0]["seed"]["tag"], "limit": 12},
    ).json()
    assert filtered["rows"]
    assert all(r["seed"]["tag"] == exp["rows"][0]["seed"]["tag"]
               for r in filtered["rows"])
    searched = client.get(
        "/api/recommend/explore", params={"q": "動物", "limit": 12}
    ).json()
    assert searched["total"] >= 1
    assert any("動物" in r["seed"]["word"] or
               any("動物" in w["word"] for w in r["words"])
               for r in searched["rows"])
    related = client.get(
        "/api/recommend/explore", params={"q": "樹木", "limit": 12}
    ).json()
    assert related["total"] == 1
    assert related["rows"][0]["seed"]["word"] == "植物"
    assert [w["word"] for w in related["rows"][0]["words"]] == ["樹木"]


def test_explore_kana_query_rejects_arbitrary_reading_substrings(tmp_path):
    app, client, data_dir = _make_app(tmp_path)
    recommend.build_pool(
        data_dir, data_dir / "index", data_dir / "catalog.db"
    )
    con = sqlite3.connect(recommend.db_path(data_dir))
    try:
        con.execute(
            "UPDATE relations SET reading = ? WHERE word_norm = ?",
            ("おんなるい", "樹木"),
        )
        con.commit()
    finally:
        con.close()
    result = recommend.explore(
        recommend.db_path(data_dir), query="なる", limit=12
    )
    assert result["total"] == 0


def test_live_explore_resolves_kana_and_inflection(tmp_path):
    app, client, data_dir = _make_app(tmp_path)
    recommend.build_pool(
        data_dir, data_dir / "index", data_dir / "catalog.db"
    )
    _add_reading(data_dir, "切ない", "せつない")

    kana = recommend.live_explore(
        data_dir, data_dir / "index", data_dir / "catalog.db", "せつない"
    )
    assert kana["live"] is True
    assert kana["rows"][0]["seed"]["word"] == "切ない"
    assert kana["rows"][0]["seed"]["reading"] == "せつない"
    assert {"物悲しい", "心苦しい", "やるせない"} <= {
        w["word"] for w in kana["rows"][0]["words"]
    }

    inflected = recommend.live_explore(
        data_dir, data_dir / "index", data_dir / "catalog.db", "切なく"
    )
    assert inflected["rows"][0]["seed"]["word"] == "切ない"


def test_recommend_explore_falls_back_to_live_thesaurus(tmp_path):
    app, client, data_dir = _make_app(tmp_path)
    recommend.build_pool(
        data_dir, data_dir / "index", data_dir / "catalog.db"
    )
    _add_reading(data_dir, "切ない", "せつない")

    live = client.get(
        "/api/recommend/explore", params={"q": "せつない", "limit": 12}
    ).json()
    assert live["live"] is True
    assert live["total"] == 1
    assert live["rows"][0]["seed"]["word"] == "切ない"
    assert all("morphemes" in w for w in live["rows"][0]["words"])


class _FakeFeature:
    def __init__(self, pos1, pos2):
        self.pos1 = pos1
        self.pos2 = pos2


class _FakeNode:
    def __init__(self, pos1, pos2):
        self.feature = _FakeFeature(pos1, pos2)


def test_pos_filter_rejects_function_words_and_proper_nouns():
    f = recommend._PosFilter(None, None, "auto")
    table = {
        "猫": ("名詞", "普通名詞"),
        "東京": ("名詞", "固有名詞"),
        "そして": ("接続詞", "*"),
        "の": ("助詞", "格助詞"),
        "それ": ("代名詞", "*"),
        "走る": ("動詞", "一般"),
    }
    f.tagger = lambda word: [_FakeNode(*table[word])] if word in table else []
    assert f.allowed("猫") is True
    assert f.allowed("走る") is True
    assert f.allowed("東京") is False
    assert f.allowed("そして") is False
    assert f.allowed("の") is False
    assert f.allowed("それ") is False


def test_seed_sources_and_references_prefer_word_dictionary_types():
    dicts = [
        {"id": "th", "name": "類語", "tags": ["thesaurus"], "priority": 0},
        {"id": "zh", "name": "日汉", "tags": ["ja_zh"], "priority": 1},
        {"id": "dual", "name": "双解", "tags": ["dual", "ja_zh"], "priority": 2},
        {"id": "jj", "name": "国語", "tags": ["ja_ja"], "priority": 3},
        {"id": "gr", "name": "文法", "tags": ["grammar"], "priority": 4},
    ]
    sources = recommend._pick_seed_sources(dicts)
    ids = {d["id"] for d in sources}
    assert "th" in ids and "zh" in ids and "dual" in ids and "jj" in ids
    assert "gr" not in ids
    refs = recommend._pick_reference_dicts(dicts)
    assert refs[0]["id"] == "zh" or refs[0]["id"] == "dual"
    assert all("grammar" not in d["tags"] for d in refs)


def test_new_candidates_rotate_to_another_dictionary_type():
    seeds = [
        {"id": 1, "word_norm": "a", "tag": "thesaurus", "dict_id": "th",
         "grp": "g1", "coverage": 10},
        {"id": 2, "word_norm": "b", "tag": "ja_ja", "dict_id": "jj",
         "grp": "g1", "coverage": 4},
        {"id": 3, "word_norm": "c", "tag": "ja_zh", "dict_id": "zh",
         "grp": "g2", "coverage": 2},
    ]
    fam = seeds[0]
    pool = recommend._new_candidates(seeds, fam, "2026-12-03", 0)
    assert pool
    assert all(s["tag"] != "thesaurus" for s in pool)
    assert {s["tag"] for s in pool} == {"ja_ja", "ja_zh"}


def test_build_requires_thesaurus(tmp_path):
    root = tmp_path / "dicts"
    d = root / "国語辞典"
    d.mkdir(parents=True)
    with open(d / "国語辞典.mdx", "wb") as f:
        MDictWriter({"猫": "ねこ"}, title="国語辞典", description="").write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    TestClient(app, client=("127.0.0.1", 12345)).get("/api/dictionaries")
    try:
        recommend.build_pool(
            tmp_path / "data", tmp_path / "data" / "index",
            tmp_path / "data" / "catalog.db",
        )
    except ValueError as exc:
        assert "类语词典" in str(exc)
    else:
        raise AssertionError("build should have failed without a thesaurus dictionary")


def test_explore_live_fallback_accepts_single_character_query(tmp_path):
    app, client, data_dir = _make_app(tmp_path)
    recommend.build_pool(
        data_dir, data_dir / "index", data_dir / "catalog.db"
    )
    # A thesaurus added after the pool was built: the word is not in the pool,
    # so only the live path can answer. One-character queries used to be
    # excluded by a len >= 2 guard, which made 猫 return zero rows.
    second = tmp_path / "dicts" / "猫類語"
    second.mkdir(parents=True)
    targets = ["ねこ", "小猫", "子猫", "野良猫", "飼い猫", "猫科"]
    entries = {
        "猫": " / ".join(f'<a href="entry://{t}">{t}</a>' for t in targets),
    }
    for word in targets:
        entries[word] = word + " の説明"
    with open(second / "猫類語.mdx", "wb") as f:
        MDictWriter(entries, title="猫類語", description="").write(f)
    client.post("/api/rescan")
    live = client.get(
        "/api/recommend/explore", params={"q": "猫", "limit": 12}
    ).json()
    assert live["live"] is True
    assert live["total"] >= 1
    assert live["rows"][0]["seed"]["word"] == "猫"
