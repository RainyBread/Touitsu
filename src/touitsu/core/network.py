"""LAN availability: bind mode, pairing token, address discovery.

Three modes: localhost (default, loopback only), lan (0.0.0.0, remote reads
open, remote writes require a one-time pairing token), off (loopback only).
Public exposure and HTTPS advanced APIs are explicitly out of scope.
"""
from __future__ import annotations

import json
import secrets
import socket
import threading
import time
from pathlib import Path

from .ops import atomic

WRITE_METHODS = {"POST", "PUT", "PATCH", "DELETE"}

SESSION_TTL_SECONDS = 12 * 60 * 60
PAIR_MAX_ATTEMPTS = 5
PAIR_WINDOW_SECONDS = 60


def resolve_bind(mode: str) -> str:
    return "0.0.0.0" if mode == "lan" else "127.0.0.1"


def is_local_host(host: str | None) -> bool:
    return host in (
        "127.0.0.1", "::1", "localhost", "",
        "::ffff:127.0.0.1", "::ffff:0:1",
    )


class SessionStore:
    """Short-lived in-memory pair sessions (HttpOnly cookie values)."""

    def __init__(self, ttl: int = SESSION_TTL_SECONDS):
        self.ttl = ttl
        self._items: dict[str, float] = {}
        self._lock = threading.Lock()

    def create(self) -> tuple[str, float]:
        sid = secrets.token_urlsafe(32)
        expires = time.time() + self.ttl
        with self._lock:
            self._prune_locked()
            self._items[sid] = expires
        return sid, expires

    def valid(self, sid: str | None) -> bool:
        if not sid:
            return False
        now = time.time()
        with self._lock:
            exp = self._items.get(sid)
            if not exp or exp <= now:
                self._items.pop(sid, None)
                return False
            return True

    def revoke(self, sid: str | None) -> None:
        if not sid:
            return
        with self._lock:
            self._items.pop(sid, None)

    def clear(self) -> None:
        with self._lock:
            self._items.clear()

    def _prune_locked(self) -> None:
        now = time.time()
        for sid in [s for s, exp in self._items.items() if exp <= now]:
            self._items.pop(sid, None)


class PairLimiter:
    """Per-IP failed-attempt limiter with exponential backoff."""

    def __init__(self, max_attempts: int = PAIR_MAX_ATTEMPTS, window: int = PAIR_WINDOW_SECONDS):
        self.max_attempts = max_attempts
        self.window = window
        self._state: dict[str, list] = {}
        self._lock = threading.Lock()

    def allowed(self, ip: str) -> bool:
        now = time.time()
        with self._lock:
            entry = self._state.get(ip)
            if not entry:
                return True
            count, last, blocked_until = entry
            if blocked_until and now < blocked_until:
                return False
            if now - last > self.window and not blocked_until:
                self._state.pop(ip, None)
            return True

    def failure(self, ip: str) -> None:
        now = time.time()
        with self._lock:
            count, last, blocked_until = self._state.get(ip, (0, now, 0.0))
            count += 1
            if count >= self.max_attempts:
                # 30s, 60s, 120s ... capped at the normal window * 10.
                delay = min(30 * (2 ** max(0, count - self.max_attempts)), self.window * 10)
                blocked_until = now + delay
            self._state[ip] = [count, now, blocked_until]

    def success(self, ip: str) -> None:
        with self._lock:
            self._state.pop(ip, None)


def is_write_path(path: str) -> bool:
    return path.startswith("/api/")


@atomic
def get_pairing_token(data_dir: str) -> str:
    """Return the persistent one-time pairing token, generating if absent."""
    p = Path(data_dir) / "pairing.json"
    if p.exists():
        try:
            tok = json.loads(p.read_text(encoding="utf-8")).get("token")
            if tok:
                return tok
        except (json.JSONDecodeError, OSError):
            pass
    tok = secrets.token_urlsafe(16)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps({"token": tok}), encoding="utf-8")
    return tok


@atomic
def rotate_pairing_token(data_dir: str) -> str:
    """Generate a new master token (existing sessions are cleared by caller)."""
    p = Path(data_dir) / "pairing.json"
    tok = secrets.token_urlsafe(16)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps({"token": tok}), encoding="utf-8")
    return tok


def lan_address() -> str | None:
    """Best-effort primary LAN IPv4 (no traffic sent)."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        addr = s.getsockname()[0]
        s.close()
        return addr
    except OSError:
        return None