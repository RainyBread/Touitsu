import time

import pytest
from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app


@pytest.fixture()
def client(tmp_path):
    root = tmp_path / "dicts"
    d = root / "ContentDict"
    d.mkdir(parents=True)
    entries = {
        "猫": '<a href="sound://audio/neko.mp3">play</a><br>猫が好きです。cat',
        "犬": "犬と散歩",
        "ねこ": "@@@LINK=猫",
    }
    with open(d / "ContentDict.mdx", "wb") as f:
        MDictWriter(entries, title="Content", description="").write(f)
    with open(d / "ContentDict.mdd", "wb") as f:
        MDictWriter(
            {"\\audio\\neko.mp3": b"FAKE_MP3"},
            title="r", description="", is_mdd=True,
        ).write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    return TestClient(app, client=("127.0.0.1", 12345))


def _wait_job(client, job_id, timeout=10):
    deadline = time.time() + timeout
    while time.time() < deadline:
        job = client.get(f"/api/jobs/{job_id}").json()
        if job["state"] in ("done", "error", "cancelled"):
            return job
        time.sleep(0.03)
    raise AssertionError("job did not finish")


def test_content_status_and_search_requires_index(client):
    status = client.get("/api/content/status").json()
    assert status[0]["current"] is False
    r = client.get("/api/search/content", params={"q": "猫が好"}).json()
    assert r["results"] == []
    assert r["missing_index"]


def test_content_job_then_search(client):
    started = client.post("/api/jobs/content", json={}).json()
    job = _wait_job(client, started["job_id"])
    assert job["state"] == "done", job
    r = client.get("/api/search/content", params={"q": "猫が好"}).json()
    assert r["results"]
    assert r["results"][0]["key"] == "猫"
    assert "<mark>" in r["results"][0]["content_snippet"]
    assert "cat" in r["results"][0]["html"]
    assert r["missing_index"] == []

    short = client.get("/api/search/content", params={"q": "猫"}).json()
    assert short["short_query"] is True
    assert short["results"][0]["key"] == "猫"


def test_anki_export_api_csv_and_zip(client):
    did = client.get("/api/dictionaries").json()[0]["id"]
    csv_res = client.post(
        "/api/export/anki",
        json={"items": [{"dict_id": did, "key": "猫"}], "include_audio": False},
    )
    assert csv_res.status_code == 200
    assert csv_res.headers["content-type"].startswith("text/csv")
    assert "cat" in csv_res.content.decode("utf-8-sig")
    assert csv_res.headers["x-touitsu-notes"] == "1"

    zip_res = client.post(
        "/api/export/anki",
        json={"items": [{"dict_id": did, "key": "猫"}], "include_audio": True},
    )
    assert zip_res.status_code == 200
    assert zip_res.headers["content-type"] == "application/zip"
    assert zip_res.content[:2] == b"PK"
    assert zip_res.headers["x-touitsu-audio"] == "1"
