import time

from fastapi.testclient import TestClient
from mdict_utils.base.writemdict import MDictWriter

from touitsu.api.server import create_app
from touitsu.core.jobs import JobCancelled, JobManager


def _app(tmp_path):
    root = tmp_path / "dicts"
    d = root / "J"
    d.mkdir(parents=True)
    with open(d / "J.mdx", "wb") as f:
        MDictWriter({"猫": "cat", "犬": "dog"}, title="J", description="").write(f)
    app = create_app(data_dir=tmp_path / "data", source_dirs=[str(root)])
    return app


def test_job_manager_progress_and_cancel():
    mgr = JobManager()

    def fn(progress, cancel):
        for i in range(10):
            if cancel.is_set():
                raise JobCancelled()
            progress("work", i, 10, i * 10)
            time.sleep(0.01)
        return {"ok": True}

    jid = mgr.start("test", "t", fn)
    assert mgr.get(jid)["state"] in ("running", "done")
    assert mgr.cancel(jid)
    for _ in range(50):
        job = mgr.get(jid)
        if job["state"] in ("cancelled", "done", "error"):
            break
        time.sleep(0.01)
    assert mgr.get(jid)["state"] == "cancelled"


def test_diagnose_job_api(tmp_path):
    app = _app(tmp_path)
    client = TestClient(app, client=("127.0.0.1", 12345))
    did = client.get("/api/dictionaries").json()[0]["id"]
    r = client.post(f"/api/jobs/repair/diagnose/{did}")
    assert r.status_code == 200
    jid = r.json()["job_id"]
    job = None
    for _ in range(100):
        job = client.get(f"/api/jobs/{jid}").json()
        if job["state"] in ("done", "error", "cancelled"):
            break
        time.sleep(0.01)
    assert job["state"] == "done"
    assert "findings" in job["result"]
    assert job["percent"] == 100.0


def test_jobs_list_api(tmp_path):
    app = _app(tmp_path)
    client = TestClient(app, client=("127.0.0.1", 12345))
    assert client.get("/api/jobs").json() == []
