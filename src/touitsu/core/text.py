"""HTML -> readable text used by content search and Anki export."""
from __future__ import annotations

import html as html_mod
import re

from bs4 import BeautifulSoup

_WS_RE = re.compile(r"[ \t ]+")
_NL_RE = re.compile(r"\n{3,}")


def html_to_text(html: str, max_chars: int = 0) -> str:
    """Extract readable text, preserving block/line boundaries.

    Dictionary HTML often contains ruby, tables and nested divs. ``get_text``
    with a newline separator keeps those boundaries useful for card backs and
    snippets; script/style/noscript are removed first.
    """
    text = str(html or "")
    if not text.strip():
        return ""
    soup = BeautifulSoup(text, "html.parser")
    for bad in soup(["script", "style", "noscript", "template"]):
        bad.decompose()
    for br in soup.find_all("br"):
        br.replace_with("\n")
    raw = soup.get_text("\n")
    raw = html_mod.unescape(raw)
    raw = raw.replace("\r\n", "\n").replace("\r", "\n")
    raw = _WS_RE.sub(" ", raw)
    raw = "\n".join(line.strip() for line in raw.split("\n"))
    raw = _NL_RE.sub("\n\n", raw).strip()
    if max_chars and len(raw) > max_chars:
        raw = raw[:max_chars].rstrip() + "…"
    return raw


def snippet_for(text: str, query: str, radius: int = 48) -> str:
    """HTML-safe snippet with the literal query marked."""
    text = str(text or "")
    q = str(query or "").strip()
    if not text:
        return ""
    idx = text.lower().find(q.lower()) if q else -1
    if idx < 0:
        body = text[: radius * 2].strip()
        return html_mod.escape(body) + ("…" if len(text) > radius * 2 else "")
    start = max(0, idx - radius)
    end = min(len(text), idx + len(q) + radius)
    prefix = "…" if start else ""
    suffix = "…" if end < len(text) else ""
    before = html_mod.escape(text[start:idx])
    hit = html_mod.escape(text[idx:idx + len(q)])
    after = html_mod.escape(text[idx + len(q):end])
    return f"{prefix}{before}<mark>{hit}</mark>{after}{suffix}"
