"""In-memory long-operation jobs with progress and cooperative cancellation.

The registry lives on ``app.state`` (not module-global) so tests and multiple
app instances are isolated. Only one heavy job runs at a time to avoid
competing full-dictionary scans/repacks.
"""
from __future__ import annotations

import threading
import time
import uuid
from typing import Any, Callable


class JobCancelled(Exception):
    pass


class JobManager:
    def __init__(self, max_age_seconds: int = 3600):
        self.max_age_seconds = max_age_seconds
        self._lock = threading.Lock()
        self._jobs: dict[str, dict] = {}

    def start(self, kind: str, title: str, fn: Callable[[Callable, threading.Event], Any]) -> str:
        with self._lock:
            self._prune_locked()
            if any(j["state"] in ("queued", "running", "cancelling") for j in self._jobs.values()):
                raise RuntimeError("已有重任务在运行")
            job_id = uuid.uuid4().hex[:16]
            self._jobs[job_id] = {
                "id": job_id,
                "kind": kind,
                "title": title,
                "state": "running",
                "phase": "",
                "done": 0,
                "total": 0,
                "percent": 0.0,
                "message": "",
                "result": None,
                "error": None,
                "created_at": time.time(),
            }
            cancel = threading.Event()
            self._jobs[job_id]["_cancel"] = cancel
        thread = threading.Thread(
            target=self._run, args=(job_id, fn, cancel), daemon=True,
            name=f"touitsu-job-{kind}",
        )
        thread.start()
        return job_id

    def _run(self, job_id: str, fn, cancel: threading.Event) -> None:
        def progress(
            phase: str | None = None,
            done: int | None = None,
            total: int | None = None,
            percent: float | None = None,
            message: str | None = None,
        ) -> None:
            if cancel.is_set() and phase is not None and phase.startswith("cancel"):
                raise JobCancelled()
            with self._lock:
                job = self._jobs.get(job_id)
                if not job:
                    return
                if phase is not None:
                    job["phase"] = phase
                if done is not None:
                    job["done"] = max(0, int(done))
                if total is not None:
                    job["total"] = max(0, int(total))
                if percent is not None:
                    job["percent"] = max(job["percent"], min(100.0, float(percent)))
                elif job["total"]:
                    calc = 100.0 * job["done"] / job["total"]
                    job["percent"] = max(job["percent"], min(100.0, calc))
                if message is not None:
                    job["message"] = message
                job["_cancel"] = cancel

        try:
            result = fn(progress, cancel)
            with self._lock:
                job = self._jobs.get(job_id)
                if job:
                    job["state"] = "cancelled" if cancel.is_set() else "done"
                    job["percent"] = 100.0 if not cancel.is_set() else job["percent"]
                    job["result"] = result
                    job["phase"] = job["phase"] or "完成"
        except JobCancelled:
            with self._lock:
                job = self._jobs.get(job_id)
                if job:
                    job["state"] = "cancelled"
                    job["phase"] = "已取消"
        except Exception as exc:  # surfaced to the UI, never swallowed
            with self._lock:
                job = self._jobs.get(job_id)
                if job:
                    job["state"] = "error"
                    job["error"] = str(exc)
                    job["phase"] = "失败"

    def get(self, job_id: str) -> dict | None:
        with self._lock:
            job = self._jobs.get(job_id)
            return self._public(job) if job else None

    def list(self, active_only: bool = False) -> list[dict]:
        with self._lock:
            self._prune_locked()
            jobs = [self._public(j) for j in self._jobs.values()]
        if active_only:
            jobs = [j for j in jobs if j["state"] in ("queued", "running", "cancelling")]
        return sorted(jobs, key=lambda j: j["created_at"], reverse=True)

    def cancel(self, job_id: str) -> bool:
        with self._lock:
            job = self._jobs.get(job_id)
            if not job or job["state"] not in ("queued", "running", "cancelling"):
                return False
            job["state"] = "cancelling"
            job["_cancel"].set()
            return True

    def active(self) -> dict | None:
        for job in self.list(active_only=True):
            return job
        return None

    def _public(self, job: dict) -> dict:
        return {k: v for k, v in job.items() if not k.startswith("_")}

    def _prune_locked(self) -> None:
        now = time.time()
        stale = [
            jid for jid, job in self._jobs.items()
            if job["state"] in ("done", "error", "cancelled")
            and now - job["created_at"] > self.max_age_seconds
        ]
        for jid in stale:
            self._jobs.pop(jid, None)
