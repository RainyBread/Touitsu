"""De-identified, stratified test-word snapshots.

The repository stores only headword strings and coarse buckets. Refreshing a
snapshot from local MDX assets is an explicit developer action
(``scripts/refresh_test_words.py``), never an automatic test/startup scan.
"""
from __future__ import annotations

import hashlib
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

_KANA = re.compile(r"^[぀-ヿㇰ-ㇿー]+$")
_KANJI = re.compile(r"[㐀-䶿一-鿿豈-﫿]")
_LATIN = re.compile(r"^[A-Za-z0-9０-９]+$")
_WHITESPACE = re.compile(r"\s+")


def script_class(word: str) -> str:
    w = (word or "").strip()
    if not w:
        return "other"
    if _KANA.match(w):
        return "kana"
    if _LATIN.match(w):
        return "latin"
    has_kanji = bool(_KANJI.search(w))
    has_kana = bool(re.search(r"[぀-ヿ]", w))
    if has_kanji and has_kana:
        return "mixed"
    if has_kanji:
        return "kanji"
    return "other"


def length_bucket(word: str) -> str:
    n = len(word or "")
    if n <= 2:
        return "1-2"
    if n <= 4:
        return "3-4"
    if n <= 8:
        return "5-8"
    return "9+"


def clean_word(word: str) -> str | None:
    w = (word or "").strip()
    if not w or w.startswith("@@@LINK=") or len(w) > 64:
        return None
    if _WHITESPACE.search(w) or "\x00" in w:
        return None
    if "/" in w or "\\" in w:
        return None
    return w


def sample_words(
    dictionaries: list[tuple[str, list[str]]],
    per_dict: int = 6,
    max_words: int = 120,
) -> list[dict]:
    """Stratified sample across dictionaries/scripts/length/duplicate keys.

    ``dictionaries`` is ``[(source_label, headwords), ...]``; labels are only
    used to compute an anonymous ``source_bucket`` and never stored.
    """
    buckets: dict[str, list[dict]] = defaultdict(list)
    labels = []
    for label, keys in dictionaries:
        if label not in labels:
            labels.append(label)
        source_bucket = "d" + hashlib.sha1(label.encode("utf-8")).hexdigest()[:6]
        counts = Counter(keys)
        stride = max(1, len(keys) // max(1, per_dict * 8))
        picked: list[dict] = []
        seen = set()
        for i in range(0, len(keys), stride):
            w = clean_word(keys[i])
            if not w or w in seen:
                continue
            seen.add(w)
            rec = {
                "word": w,
                "script": script_class(w),
                "length_bucket": length_bucket(w),
                "duplicate_key": counts.get(keys[i], 0) > 1,
                "source_bucket": source_bucket,
            }
            picked.append(rec)
            if len(picked) >= per_dict * 6:
                break
        # Prefer untaken strata first, then fill round-robin.
        by_stratum = defaultdict(list)
        for rec in picked:
            key = f"{rec['script']}:{rec['length_bucket']}:{int(rec['duplicate_key'])}"
            by_stratum[key].append(rec)
        for key in sorted(by_stratum):
            buckets[key].extend(by_stratum[key])
    out: list[dict] = []
    seen_words = set()
    strata = sorted(buckets)
    # Round-robin across strata so rare scripts/duplicate buckets survive.
    while strata and len(out) < max_words:
        progressed = False
        for key in list(strata):
            while buckets[key]:
                rec = buckets[key].pop(0)
                if rec["word"] in seen_words:
                    continue
                seen_words.add(rec["word"])
                out.append(rec)
                progressed = True
                break
            if not buckets[key]:
                strata.remove(key)
            if len(out) >= max_words:
                break
        if not progressed:
            break
    return out


def corpus_from_catalog(
    catalog_db: str | Path,
    per_dict: int = 6,
    max_words: int = 120,
) -> dict:
    """Read real headwords read-only from the local catalog (never MDX bodies)."""
    from . import catalog
    from .mdxio import LazyMDict

    dictionaries = []
    for d in catalog.list_dictionaries_readonly(str(catalog_db)):
        path = d.get("mdx_path")
        if not path or not Path(path).exists():
            continue
        try:
            keys = LazyMDict(path).keys()
        except Exception:
            continue
        if keys:
            dictionaries.append((d.get("name") or d.get("id") or path, keys))
    words = sample_words(dictionaries, per_dict=per_dict, max_words=max_words)
    return {
        "version": 1,
        "note": "De-identified headword snapshot; no paths, names, or definitions.",
        "words": words,
    }


def validate_corpus(data: dict) -> list[str]:
    errors = []
    if not isinstance(data, dict) or data.get("version") != 1:
        return ["version 必须为 1"]
    words = data.get("words")
    if not isinstance(words, list) or not words:
        return ["words 必须为非空数组"]
    seen = set()
    for i, rec in enumerate(words):
        if not isinstance(rec, dict):
            errors.append(f"words[{i}] 不是对象")
            continue
        w = rec.get("word")
        if not isinstance(w, str) or not w.strip():
            errors.append(f"words[{i}].word 为空")
            continue
        if w in seen:
            errors.append(f"重复词：{w}")
        seen.add(w)
        if rec.get("script") not in ("kana", "kanji", "mixed", "latin", "other"):
            errors.append(f"{w}: script 非法")
        if rec.get("length_bucket") not in ("1-2", "3-4", "5-8", "9+"):
            errors.append(f"{w}: length_bucket 非法")
        if not isinstance(rec.get("duplicate_key"), bool):
            errors.append(f"{w}: duplicate_key 必须为布尔")
        if not isinstance(rec.get("source_bucket"), str):
            errors.append(f"{w}: source_bucket 必须为字符串")
    return errors


def write_corpus(path: str | Path, data: dict) -> None:
    errors = validate_corpus(data)
    if errors:
        raise ValueError("；".join(errors[:10]))
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def load_corpus(path: str | Path) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))
