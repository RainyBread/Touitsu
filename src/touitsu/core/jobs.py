"""In-memory long-operation jobs with progress, queueing and cancellation.

The registry lives on ``app.state`` (not module-global) so tests and multiple
app instances are isolated.

Heavy operations are grouped by a resource key (index, readings, content,
recommend, repair, frequency). Two jobs may run at once when their resources
differ; a second job for the same resource waits in FIFO order instead of
failing with a 409. This keeps a newly imported dictionary's automatic index
job from being dropped just because the recommendation pool is rebuilding.
"""
from __future__ import annotations

import threading
import time
import uuid
from typing import Any, Callable


class JobCancelled(Exception):
    pass


class JobManager:
    def __init__(
        self,
        max_age_seconds: int = 3600,
        max_concurrent: int = 2,
        max_queue: int = 64,
    ):
        self.max_age_seconds = max_age_seconds
        self.max_concurrent = max(1, int(max_concurrent))
        self.max_queue = max(1, int(max_queue))
        self._lock = threading.Lock()
        self._jobs: dict[str, dict] = {}
        self._queue: list[str] = []
        self._running: dict[str, str] = {}
        self._threads: dict[str, threading.Thread] = {}

    def start(
        self,
        kind: str,
        title: str,
        fn: Callable[[Callable, threading.Event], Any],
        resource: str | None = None,
    ) -> str:
        with self._lock:
            self._prune_locked()
            queued = [
                jid for jid in self._queue
                if self._jobs.get(jid, {}).get("state") == "queued"
            ]
            if len(queued) >= self.max_queue:
                raise RuntimeError("后台任务队列已满，请稍后再试")
            job_id = uuid.uuid4().hex[:16]
            cancel = threading.Event()
            self._jobs[job_id] = {
                "id": job_id,
                "kind": kind,
                "title": title,
                "resource": resource or kind,
                "state": "queued",
                "phase": "",
                "done": 0,
                "total": 0,
                "percent": 0.0,
                "message": "",
                "result": None,
                "error": None,
                "created_at": time.time(),
                "_cancel": cancel,
                "_fn": fn,
            }
            self._queue.append(job_id)
            self._pump_locked()
            return job_id

    def _pump_locked(self) -> None:
        """Start queued jobs while a concurrency slot and resource are free."""
        while self._queue and len(self._running) < self.max_concurrent:
            chosen: tuple[int, str] | None = None
            for index, job_id in enumerate(self._queue):
                job = self._jobs.get(job_id)
                if not job or job["state"] != "queued":
                    continue
                if job["resource"] in self._running.values():
                    continue
                chosen = (index, job_id)
                break
            if chosen is None:
                return
            index, job_id = chosen
            self._queue.pop(index)
            job = self._jobs[job_id]
            job["state"] = "running"
            cancel = job["_cancel"]
            thread = threading.Thread(
                target=self._run,
                args=(job_id, job["_fn"], cancel),
                daemon=True,
                name=f"touitsu-job-{job['kind']}",
            )
            self._running[job_id] = job["resource"]
            self._threads[job_id] = thread
            thread.start()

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
        finally:
            with self._lock:
                self._running.pop(job_id, None)
                self._threads.pop(job_id, None)
                self._pump_locked()

    def get(self, job_id: str) -> dict | None:
        with self._lock:
            job = self._jobs.get(job_id)
            return self._public(job) if job else None

    def list(self, active_only: bool = False) -> list[dict]:
        with self._lock:
            self._prune_locked()
            jobs = [self._public(j) for j in self._jobs.values()]
        if active_only:
            jobs = [
                j for j in jobs
                if j["state"] in ("queued", "running", "cancelling")
            ]
        return sorted(jobs, key=lambda j: j["created_at"], reverse=True)

    def cancel(self, job_id: str) -> bool:
        with self._lock:
            job = self._jobs.get(job_id)
            if not job:
                return False
            if job["state"] == "queued":
                job["state"] = "cancelled"
                job["phase"] = "已取消"
                try:
                    self._queue.remove(job_id)
                except ValueError:
                    pass
                self._pump_locked()
                return True
            if job["state"] not in ("running", "cancelling"):
                return False
            job["state"] = "cancelling"
            job["_cancel"].set()
            return True

    def active(self) -> dict | None:
        for job in self.list(active_only=True):
            if job["state"] in ("running", "cancelling"):
                return job
        active = self.list(active_only=True)
        return active[0] if active else None

    def _public(self, job: dict) -> dict:
        out = {k: v for k, v in job.items() if not k.startswith("_")}
        if job["state"] == "queued":
            try:
                out["queue_position"] = self._queue.index(job["id"]) + 1
            except ValueError:
                out["queue_position"] = 0
        return out

    def _prune_locked(self) -> None:
        now = time.time()
        stale = [
            jid for jid, job in self._jobs.items()
            if job["state"] in ("done", "error", "cancelled")
            and now - job["created_at"] > self.max_age_seconds
        ]
        for jid in stale:
            self._jobs.pop(jid, None)
            try:
                self._queue.remove(jid)
            except ValueError:
                pass
