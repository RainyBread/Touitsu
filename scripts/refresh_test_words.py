#!/usr/bin/env python
"""Explicitly refresh the de-identified test-word snapshot.

Examples:
  python scripts/refresh_test_words.py --catalog data/catalog.db
  python scripts/refresh_test_words.py --check tests/data/test_words.json

This script is never run automatically by pytest or the app; it reads local
MDX headwords only and writes word strings + coarse buckets, never paths,
dictionary names, or definitions.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from touitsu.core import testcorpus  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", default="data/catalog.db")
    ap.add_argument("--out", default="tests/data/test_words.json")
    ap.add_argument("--per-dict", type=int, default=6)
    ap.add_argument("--max", type=int, default=120)
    ap.add_argument("--check", nargs="?", const="tests/data/test_words.json")
    args = ap.parse_args()
    if args.check is not None:
        data = testcorpus.load_corpus(args.check)
        errors = testcorpus.validate_corpus(data)
        if errors:
            print("\n".join(errors), file=sys.stderr)
            return 1
        print(f"OK: {len(data['words'])} words")
        return 0
    data = testcorpus.corpus_from_catalog(
        args.catalog, per_dict=args.per_dict, max_words=args.max
    )
    testcorpus.write_corpus(args.out, data)
    print(f"wrote {args.out}: {len(data['words'])} words")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
