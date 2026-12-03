from __future__ import annotations

import time

from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app
from touitsu.core import recommend


def _write_thesaurus(path):
    path.mkdir(parents=True, exist_ok=True)
    animal_targets = ["生物", "鉱物", "食物", "動物園", "風物", "森林"]
    plant_targets = ["樹木", "花びら", "草花", "根元", "葉っぱ", "山林"]
    entries = {
        "動物": " / ".join(
            f'<a href="entry://{t}">{t}</a>' for t in animal_targets
        ),
        "植物": " / ".join(
            f'<a href="entry://{t}">{t}</a>' for t in plant_targets
        ),
    }
    for word in animal_targets + plant_targets:
        entries.setdefault(word, word + " の説明")
    with open(path / "類語辞典.mdx", "wb") as f:
        MDictWriter(entries, title="類語辞典", description="").write(f)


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
