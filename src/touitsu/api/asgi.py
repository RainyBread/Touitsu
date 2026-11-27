"""ASGI entrypoint.

Keeping app creation here (instead of ``server.py``) means importing
``touitsu.api.server`` for tests or helpers no longer scans the real
``data/`` directory or starts background threads.
"""
from __future__ import annotations

from .server import create_app

app = create_app()
