import json

import pytest
from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.core import network


def test_resolve_bind():
    assert network.resolve_bind("lan") == "0.0.0.0"
    assert network.resolve_bind("localhost") == "127.0.0.1"
    assert network.resolve_bind("off") == "127.0.0.1"


def test_is_local_and_write_path():
    assert network.is_local_host("127.0.0.1")
    assert network.is_local_host("::1")
    assert not network.is_local_host("192.168.1.5")
    assert network.is_write_path("/api/dictionaries/x")
    assert network.is_write_path("/api/scan")  # scan needs pairing in LAN mode
    assert not network.is_write_path("/static/app.js")  # non-api


def test_pairing_token_persists(tmp_path):
    t1 = network.get_pairing_token(str(tmp_path))
    t2 = network.get_pairing_token(str(tmp_path))
    assert t1 == t2 and len(t1) > 10


@pytest.fixture()
def lan_app(tmp_path):
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    (data_dir / "config.json").write_text(
        json.dumps({"network": {"mode": "lan", "mdns_name": "touitsu"}}), encoding="utf-8"
    )
    root = tmp_path / "dicts" / "A"
    root.mkdir(parents=True)
    with open(root / "A.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="A", description="").write(f)
    from touitsu.api.server import create_app

    app = create_app(data_dir=data_dir, source_dirs=[str(tmp_path / "dicts")])
    return app, data_dir


def test_lan_remote_write_requires_token(lan_app):
    app, data_dir = lan_app
    client = TestClient(app)  # client host 'testclient' => remote
    did = client.get("/api/dictionaries").json()[0]["id"]
    assert client.get("/api/dictionaries").status_code == 200  # read open
    r = client.post(f"/api/dictionaries/{did}", json={"enabled": False})
    assert r.status_code == 401
    token = network.get_pairing_token(str(data_dir))
    r2 = client.post(
        f"/api/dictionaries/{did}", json={"enabled": False}, headers={"X-Touitsu-Token": token}
    )
    assert r2.status_code == 200


def test_pair_session_and_rotate(lan_app):
    app, data_dir = lan_app
    client = TestClient(app)
    token = network.get_pairing_token(str(data_dir))
    did = client.get("/api/dictionaries").json()[0]["id"]

    bad = client.post("/api/pair", json={"token": "wrong"})
    assert bad.status_code == 401
    ok = client.post("/api/pair", json={"token": token})
    assert ok.status_code == 200
    cookie = ok.headers.get("set-cookie", "").lower()
    assert "max-age=43200" in cookie
    assert "expires=" in cookie
    assert client.get("/api/pair/status").json()["paired"] is True
    assert client.post(f"/api/dictionaries/{did}", json={"enabled": False}).status_code == 200

    # Cross-site writes are rejected even with a session cookie.
    evil = client.post(
        f"/api/dictionaries/{did}",
        json={"enabled": True},
        headers={"Origin": "http://evil.example"},
    )
    assert evil.status_code == 403

    rotated = client.post("/api/pair/rotate", headers={"X-Touitsu-Token": token})
    assert rotated.status_code == 200
    assert rotated.json()["token"] != token
    # Rotation clears all sessions.
    assert client.post(f"/api/dictionaries/{did}", json={"enabled": True}).status_code == 401


def test_pair_rate_limit(lan_app):
    app, _ = lan_app
    client = TestClient(app)
    for _ in range(5):
        assert client.post("/api/pair", json={"token": "wrong"}).status_code == 401
    assert client.post("/api/pair", json={"token": "wrong"}).status_code == 429


def test_lan_scan_requires_pairing(lan_app):
    app, data_dir = lan_app
    client = TestClient(app)
    r = client.post("/api/scan", json={"path": "nonexistent"})
    assert r.status_code == 401
    token = network.get_pairing_token(str(data_dir))
    r2 = client.post(
        "/api/scan", json={"path": "nonexistent"}, headers={"X-Touitsu-Token": token}
    )
    assert r2.status_code == 400  # authenticated but bad path


def test_localhost_mode_no_guard(tmp_path):
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    root = tmp_path / "dicts" / "A"
    root.mkdir(parents=True)
    with open(root / "A.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="A", description="").write(f)
    from touitsu.api.server import create_app

    app = create_app(data_dir=data_dir, source_dirs=[str(tmp_path / "dicts")])
    client = TestClient(app, client=("127.0.0.1", 12345))
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.post(f"/api/dictionaries/{did}", json={"enabled": False})
    assert r.status_code == 200  # localhost mode: local writes need no token