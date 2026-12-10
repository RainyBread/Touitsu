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


def test_same_resource_jobs_queue_instead_of_failing():
    import threading

    mgr = JobManager(max_concurrent=2)
    order = []
    gate = threading.Event()

    def make(tag):
        def fn(progress, cancel):
            order.append((tag, "start"))
            progress(tag, 0, 1, 0.0)
            if tag == "a":
                gate.wait(2)
            order.append((tag, "end"))
            return tag
        return fn

    first = mgr.start("a", "a", make("a"), resource="r")
    second = mgr.start("b", "b", make("b"), resource="r")
    assert mgr.get(first)["state"] == "running"
    assert mgr.get(second)["state"] == "queued"
    gate.set()
    for _ in range(100):
        if mgr.get(first)["state"] == "done" and mgr.get(second)["state"] == "done":
            break
        time.sleep(0.02)
    assert mgr.get(first)["state"] == "done"
    assert mgr.get(second)["state"] == "done"
    assert order == [("a", "start"), ("a", "end"), ("b", "start"), ("b", "end")]


def test_cancelling_a_queued_job_removes_it():
    import threading

    mgr = JobManager(max_concurrent=2)
    gate = threading.Event()
    ran = []

    def blocker(progress, cancel):
        gate.wait(2)
        return "a"

    def queued(progress, cancel):
        ran.append("b")
        return "b"

    first = mgr.start("a", "a", blocker, resource="r")
    second = mgr.start("b", "b", queued, resource="r")
    assert mgr.cancel(second)
    assert mgr.get(second)["state"] == "cancelled"
    gate.set()
    for _ in range(100):
        if mgr.get(first)["state"] == "done":
            break
        time.sleep(0.02)
    assert mgr.get(first)["state"] == "done"
    assert ran == []
