#!/usr/bin/env python3
"""Extract numeric pitch-rule examples from a local 新明解 accent MDX.

This is a development audit tool, not a runtime data source. It reads the
user-owned dictionary read-only and writes only derived labels/nuclei to an
ignored local path (default: data/pitch-audit/accent-rules.json). Never commit
dictionary prose, tables, audio or images.

Usage:
    .venv/Scripts/python scripts/pitch_rule_audit.py \
        --dict "E:/.../新明解アクセント 第2版.mdx" [--out data/pitch-audit/rules.json]
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

from bs4 import BeautifulSoup

from mdict_utils.base.readmdict import MDX

RULE_PREFIX = "アクセント習得法則・"
_SMALL_KANA = set("ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ")
_MORA_MARKERS = set("っんーッン")


def aria_nucleus(label: str) -> int | None:
    """Convert ``タベ＼ル``/``ハタラク￣``/``{キ}（テ＼）`` to a nucleus.

    ``＼`` after a mora means that mora is the nucleus; no ``＼`` means
    heiban (0). Unparseable diagram labels return None.
    """
    if not label or "音调图" in label:
        return None
    fall = max(label.find("＼"), label.find("┄"))
    text = label if fall < 0 else label[:fall]
    morae = 0
    for char in text:
        if char in "{}（）()［］[]、，,;；・ 　ﾞ゛":
            continue
        if char in "￣┄°＊*":
            continue
        if "\u3040" <= char <= "\u30ff" or char in _MORA_MARKERS:
            if char in _SMALL_KANA:
                continue
            morae += 1
    if morae == 0:
        return None
    return morae if fall >= 0 else 0


def extract(mdx_path: Path, rule_filter: set[str] | None = None) -> list[dict]:
    md = MDX(str(mdx_path))
    out: list[dict] = []
    for key_bytes, value_bytes in md.items():
        key = key_bytes.decode("utf-8", "replace")
        if not key.startswith(RULE_PREFIX):
            continue
        rule = key[len(RULE_PREFIX) :]
        if rule_filter and rule not in rule_filter:
            continue
        html = value_bytes.decode("utf-8", "replace")
        soup = BeautifulSoup(html, "html.parser")
        for table_index, table in enumerate(soup.find_all("table")):
            for row_index, row in enumerate(table.find_all("tr")):
                cells = []
                for cell in row.find_all(["th", "td"]):
                    labels = [
                        node.get("aria-label")
                        for node in cell.find_all(attrs={"aria-label": True})
                    ]
                    labels = [
                        {"label": label, "nucleus": aria_nucleus(label)}
                        for label in labels
                        if isinstance(label, str) and label
                    ]
                    # Keep only short structural text, never dictionary prose.
                    text = cell.get_text(" ", strip=True)[:80]
                    cells.append({"text": text, "labels": labels})
                if any(cell["labels"] for cell in cells):
                    out.append(
                        {
                            "rule": rule,
                            "table": table_index,
                            "row": row_index,
                            "cells": cells,
                        }
                    )
    return out


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dict", required=True, type=Path)
    parser.add_argument(
        "--out",
        type=Path,
        default=Path("data/pitch-audit/accent-rules.json"),
    )
    parser.add_argument(
        "--rule",
        action="append",
        default=None,
        help="Only extract this rule number (repeatable), e.g. --rule 41",
    )
    args = parser.parse_args()
    if not args.dict.exists():
        raise SystemExit(f"dictionary not found: {args.dict}")
    rules = extract(args.dict, set(args.rule) if args.rule else None)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps({"source": str(args.dict), "rules": rules}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"wrote {len(rules)} table rows to {args.out}")


if __name__ == "__main__":
    main()
