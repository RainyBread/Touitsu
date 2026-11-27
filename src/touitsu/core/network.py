"""LAN availability: bind mode, pairing token, address discovery.

Three modes: localhost (default, loopback only), lan (0.0.0.0, remote reads
open, remote writes require a one-time pairing token), off (loopback only).
Public exposure and HTTPS advanced APIs are explicitly out of scope.
"""
from __future__ import annotations

import json
import secrets
import socket
from pathlib import Path

from .ops import atomic

WRITE_METHODS = {"POST", "PUT", "PATCH", "DELETE"}
# POST endpoints that are read-only (no mutation) — exempt from pairing.
READ_POST_PATHS = {"/api/scan"}


def resolve_bind(mode: str) -> str:
    return "0.0.0.0" if mode == "lan" else "127.0.0.1"


def is_local_host(host: str | None) -> bool:
    return host in ("127.0.0.1", "::1", "localhost", "")


def is_write_path(path: str) -> bool:
    return path.startswith("/api/") and path not in READ_POST_PATHS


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