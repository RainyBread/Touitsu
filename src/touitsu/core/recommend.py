"""Local daily word-cluster pool built from the user's dictionaries/indexes.

The pool is deliberately derived data: seeds come from enabled thesaurus
dictionaries, explicit relations come from their ``entry://`` links, and
word-family relations come from the key indexes. Nothing in this module
contains a bundled word list or a topic taxonomy; if the user's dictionaries
do not provide enough relations, the status/selection code degrades instead
of inventing content.

All output lives under ``data/recommend.db``. Source MDX/MDD files are never
modified.
"""
from __future__ import annotations

import hashlib
import json
import math
import random
import re
import sqlite3
import time
from datetime import date, datetime
from pathlib import Path
from typing import Any, Callable, Iterable
from urllib.parse import unquote

from . import catalog, lookup, tokenizer
from .japanese import deinflect, norm_key
from .mdxio import ensure_key_index, index_path_for

DB_NAME = "recommend.db"
SAMPLE_PER_SOURCE = 36
MAX_SEEDS = 240
MIN_RELATIONS = 6
MAX_RELATIONS = 28
MAX_FANOUT = 220
MAX_REFERENCES = 4
_SOURCE_TYPES = ("dual", "ja_zh", "ja_ja", "thesaurus", "etymology")

_KANA_KANJI_RE = re.compile(
    r"[぀-ヿ㐀-䶿一-鿿豈-﫿々〆ヵヶ]"
)
_ENTRY_HREF_RE = re.compile(r"""href=(["'])entry://(.*?)\1""", re.I)
_DAY_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
MAX_FAMILIAR = 12


def db_path(data_dir: str | Path) -> Path:
    return Path(data_dir) / DB_NAME


def _ro_uri(path: str | Path) -> str:
    return f"{Path(path).resolve().as_uri()}?mode=ro"


def _open_ro(path: str | Path) -> sqlite3.Connection | None:
    try:
        if not Path(path).exists():
            return None
        return sqlite3.connect(_ro_uri(path), uri=True)
    except sqlite3.DatabaseError:
        return None


def _digest(*parts: Any) -> str:
    h = hashlib.sha1()
    for part in parts:
        h.update(str(part).encode("utf-8", "replace"))
        h.update(b"\x00")
    return h.hexdigest()


_LEARNABLE_POS = {
    "名詞", "動詞", "形容詞", "形状詞", "副詞", "接頭辞", "接尾辞",
}
_PRONOUN_POS = {"代名詞", "数詞"}


class _PosFilter:
    """UniDic POS gate for seeds/cards; degrades to allow when unavailable."""

    def __init__(self, unidic_dir, mecabrc_dir, backend):
        self.cache: dict[str, bool] = {}
        self.tagger = None
        if unidic_dir and mecabrc_dir:
            try:
                self.tagger = tokenizer.get_tokenizer(
                    unidic_dir, mecabrc_dir, backend=backend or "auto"
                )
            except Exception:
                self.tagger = None

    @staticmethod
    def _pos(node) -> tuple[str | None, str | None]:
        f = node.feature
        p1 = getattr(f, "pos1", None)
        p2 = getattr(f, "pos2", None)
        try:
            if p1 is None:
                p1 = f[0] if len(f) > 0 else None
            if p2 is None:
                p2 = f[1] if len(f) > 1 else None
        except (TypeError, IndexError):
            pass
        return (str(p1) if p1 else None, str(p2) if p2 else None)

    def allowed(self, word: str) -> bool:
        if word in self.cache:
            return self.cache[word]
        if self.tagger is None:
            result = True
        else:
            try:
                nodes = list(self.tagger(word))
            except Exception:
                nodes = []
            if not nodes:
                result = True
            else:
                pos = [self._pos(n) for n in nodes]
                if any(p2 == "固有名詞" for _, p2 in pos):
                    result = False
                else:
                    result = any(
                        p1 in _LEARNABLE_POS and p2 not in _PRONOUN_POS
                        for p1, p2 in pos
                    )
        self.cache[word] = result
        return result


def _usable_word(word: str, min_len: int = 2, max_len: int = 8) -> bool:
    word = (word or "").strip()
    if not word or len(word) < min_len or len(word) > max_len:
        return False
    if not _KANA_KANJI_RE.search(word):
        return False
    if word.isdigit() or re.search(r"[\s/#'\"<>]", word):
        return False
    return True


def _enabled_dicts(catalog_db: str | Path) -> list[dict]:
    rows = catalog.list_dictionaries_readonly(str(catalog_db))
    out = []
    for d in rows:
        if not (d.get("enabled") and d.get("available", True) and d.get("mdx_path")):
            continue
        tags = d.get("tags")
        if isinstance(tags, str):
            try:
                tags = json.loads(tags)
            except (TypeError, ValueError):
                tags = []
        d["tags"] = tags or []
        out.append(d)
    return out


def _pick_reference_dicts(dicts: Iterable[dict]) -> list[dict]:
    """Up to four learning dictionaries for compounds and Anki definitions.

    Japanese-Chinese/dual dictionaries win for learner definitions, then
    Japanese dictionaries; etymology/other are fallbacks only.
    """
    def rank(d: dict):
        tags = set(d.get("tags") or [])
        if tags & {"dual", "ja_zh"}:
            group = 0
        elif "ja_ja" in tags:
            group = 1
        elif "etymology" in tags:
            group = 2
        else:
            group = 3
        return (group, int(d.get("priority") or 0), d.get("name") or "")

    return sorted(dicts, key=rank)[:MAX_REFERENCES]


def _source_type(d: dict) -> str | None:
    tags = set(d.get("tags") or [])
    for t in _SOURCE_TYPES:
        if t in tags:
            return t
    return None


def _pick_seed_sources(dicts: Iterable[dict]) -> list[dict]:
    """Balanced seed sources across dictionary types (two per type max)."""
    groups: dict[str, list[dict]] = {}
    for d in dicts:
        t = _source_type(d)
        if t:
            groups.setdefault(t, []).append(d)
    out: list[dict] = []
    for t in _SOURCE_TYPES:
        group = sorted(
            groups.get(t, []),
            key=lambda d: (int(d.get("priority") or 0), d.get("name") or ""),
        )
        out.extend(group[:2])
    return out


def dict_signature(catalog_db: str | Path, index_dir: str | Path,
                   data_dir: str | Path) -> str:
    """Cheap fingerprint of the inputs used by the pool."""
    parts: list[str] = []
    dicts = _enabled_dicts(catalog_db)
    for d in sorted(dicts, key=lambda x: x.get("id") or ""):
        parts.append(f"{d.get('id')}|{','.join(sorted(d.get('tags') or []))}"
                     f"|{d.get('mdx_path')}")
        for candidate in (
            d.get("mdx_path"),
            index_path_for(d.get("mdx_path") or "", index_dir),
        ):
            try:
                if candidate and Path(candidate).exists():
                    parts.append(str(Path(candidate).stat().st_mtime_ns))
            except OSError:
                pass
    for name in ("config.json", "frequency.db", "readings_cache.db"):
        p = Path(data_dir) / name
        try:
            if p.exists():
                parts.append(f"{name}:{p.stat().st_mtime_ns}")
        except OSError:
            pass
    return _digest("\n".join(parts))


def pool_status(database: str | Path, signature: str | None = None) -> dict:
    database = Path(database)
    if not database.exists():
        return {
            "ready": False, "built": False, "stale": False,
            "seeds": 0, "relations": 0, "built_at": None, "pool_version": None,
        }
    con = _open_ro(database)
    if con is None:
        return {
            "ready": False, "built": False, "stale": True,
            "seeds": 0, "relations": 0, "built_at": None, "pool_version": None,
        }
    try:
        meta = dict(con.execute("SELECT k, v FROM meta"))
    except sqlite3.DatabaseError:
        meta = {}
    finally:
        con.close()
    built = bool(meta)
    stale = bool(signature and meta.get("signature") != signature)
    return {
        "ready": built,
        "built": built,
        "stale": stale,
        "seeds": int(meta.get("seeds") or 0),
        "relations": int(meta.get("relations") or 0),
        "built_at": meta.get("built_at"),
        "pool_version": meta.get("pool_version"),
    }


def _sample_keys(db_path: str | Path, limit: int,
                 rng: random.Random) -> list[str]:
    con = _open_ro(db_path)
    if con is None:
        return []
    try:
        try:
            lo, hi, total = con.execute(
                "SELECT MIN(rowid), MAX(rowid), COUNT(*) FROM keys"
            ).fetchone()
        except sqlite3.DatabaseError:
            return []
        if not total or lo is None or hi is None:
            return []
        keys: list[str] = []
        seen: set[str] = set()

        def add(key: str | None) -> None:
            if key and key not in seen and _usable_word(key):
                seen.add(key)
                keys.append(key)

        if total <= limit:
            for (key,) in con.execute("SELECT key FROM keys ORDER BY rowid"):
                add(key)
                if len(keys) >= limit:
                    break
            return keys

        attempts = 0
        while len(keys) < limit and attempts < limit * 12:
            attempts += 1
            rid = rng.randint(int(lo), int(hi))
            row = con.execute(
                "SELECT key FROM keys WHERE rowid >= ? ORDER BY rowid LIMIT 1",
                (rid,),
            ).fetchone()
            add(row[0] if row else None)
        return keys
    finally:
        con.close()


def _resolve_key(con: sqlite3.Connection | None, word: str) -> str | None:
    if con is None:
        return None
    word = (word or "").strip()
    if not word:
        return None
    try:
        row = con.execute(
            "SELECT key FROM keys WHERE key = ? OR key_norm = ? "
            "ORDER BY idx LIMIT 1",
            (word, norm_key(word)),
        ).fetchone()
        return row[0] if row else None
    except sqlite3.DatabaseError:
        return None


def _targets_from_html(html: str, seed_norm: str) -> list[str]:
    out: list[str] = []
    seen: set[str] = set()
    for match in _ENTRY_HREF_RE.finditer(html or ""):
        target = unquote(match.group(2)).split("#")[0].strip()
        if not target:
            continue
        target_norm = norm_key(target)
        if not target_norm or target_norm == seed_norm or target_norm in seen:
            continue
        seen.add(target_norm)
        out.append(target)
    return out


def _reading_for(index_con: sqlite3.Connection | None,
                 cache_con: sqlite3.Connection | None, key: str) -> str | None:
    if index_con is not None:
        try:
            row = index_con.execute(
                "SELECT reading_norm FROM readings WHERE key = ?", (key,)
            ).fetchone()
            if row and row[0]:
                return str(row[0])
        except sqlite3.DatabaseError:
            pass
    if cache_con is not None:
        try:
            row = cache_con.execute(
                "SELECT reading FROM readings_cache WHERE word = ?", (key,)
            ).fetchone()
            if row and row[0]:
                return str(row[0])
        except sqlite3.DatabaseError:
            pass
    return None


def _coverage_for(freq_con: sqlite3.Connection | None,
                  word_norm: str) -> int | None:
    if freq_con is None or not word_norm:
        return None
    try:
        row = freq_con.execute(
            "SELECT dict_count FROM freq WHERE word_norm = ?", (word_norm,)
        ).fetchone()
        return int(row[0]) if row else 0
    except sqlite3.DatabaseError:
        return None


def _weight(fanout: int, coverage: int | None, word: str) -> float:
    value = 1.0 / (1.0 + math.log1p(max(0, fanout)))
    value *= 1.0 + min(int(coverage or 0), 8) * 0.08
    value /= 1.0 + 0.12 * max(0, len(word) - 2)
    return round(value, 6)


def _dict_tag(d: dict) -> str:
    tags = list(d.get("tags") or [])
    return "thesaurus" if "thesaurus" in tags else (tags[0] if tags else "other")


def _dict_group(d: dict) -> str:
    groups = list(d.get("groups") or [])
    return groups[0] if groups else ""


def build_pool(
    data_dir: str | Path,
    index_dir: str | Path,
    catalog_db: str | Path,
    progress: Callable | None = None,
    cancel: Callable | None = None,
    unidic_dir: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
) -> dict:
    """Build ``data/recommend.db`` from enabled thesaurus dictionaries.

    The build is seed-first: sample headwords from enabled thesaurus key
    indexes, resolve their explicit links, then add prefix/suffix compounds
    from up to two reference dictionaries. It does not scan every entry and
    it does not store entry bodies.
    """
    data_dir = Path(data_dir)
    index_dir = Path(index_dir)
    out = db_path(data_dir)
    progress = progress or (lambda *a, **k: None)
    cancel = cancel or (lambda: None)

    def check() -> None:
        cancel()

    dicts = _enabled_dicts(catalog_db)
    thesauri = [d for d in dicts if "thesaurus" in (d.get("tags") or [])]
    if not thesauri:
        raise ValueError("没有可用的类语词典：请导入并启用带「类语」标签的词典")
    references = _pick_reference_dicts(dicts)
    sources = _pick_seed_sources(dicts)
    pos_filter = _PosFilter(unidic_dir, mecabrc_dir, backend)

    # Make sure the indexes exist before fingerprinting the inputs; otherwise
    # the first build would immediately look stale because ensure_key_index
    # created new index files during the build.
    index_cons: dict[str, sqlite3.Connection | None] = {}
    indexed_ids: set[str] = set()
    for d in thesauri + references + sources:
        if d["id"] in indexed_ids:
            continue
        indexed_ids.add(d["id"])
        try:
            db = ensure_key_index(d["mdx_path"], str(index_dir))
            index_cons[d["id"]] = _open_ro(db)
        except Exception:
            index_cons[d["id"]] = None
    freq_con = _open_ro(data_dir / "frequency.db")
    cache_con = _open_ro(data_dir / "readings_cache.db")

    def export_target(word: str) -> tuple[str | None, str | None]:
        """Prefer a learner dictionary for Anki when the word exists there."""
        for ref in references:
            rcon = index_cons.get(ref["id"])
            rkey = _resolve_key(rcon, word)
            if rkey:
                return ref["id"], rkey
        return None, None

    candidates: list[dict] = []
    seen_candidates: set[str] = set()
    total_candidates = 0
    # Prefer seeds that appear in several enabled dictionaries. The pool used
    # to sample raw headwords uniformly, which let rare/archaic entries from a
    # single dictionary dominate a daily shelf. The floor scales with the
    # library size and disappears when frequency.db is absent.
    seed_coverage_floor = max(1, round(len(dicts) * 0.2))
    for d in sources:
        try:
            db = ensure_key_index(d["mdx_path"], str(index_dir))
        except Exception:
            continue
        rng = random.Random(int(_digest("seed", d.get("id"))[:12], 16))
        keys = _sample_keys(db, SAMPLE_PER_SOURCE, rng)
        for key in keys:
            kn = norm_key(key)
            if not kn or kn in seen_candidates:
                continue
            if not pos_filter.allowed(key):
                continue
            coverage = _coverage_for(freq_con, kn)
            # 0 also means "not present in a stale frequency.db"; only filter
            # known sub-threshold coverage so an outdated index cannot empty
            # the whole pool.
            if coverage is not None and 0 < coverage < seed_coverage_floor:
                continue
            seen_candidates.add(kn)
            candidates.append({
                "key": key, "norm": kn, "dict": d,
                "type": _source_type(d) or _dict_tag(d),
                "coverage": coverage,
            })
            total_candidates += 1

    seeds: dict[str, dict] = {}
    link_cache: dict[tuple[str, str], set[str]] = {}
    processed = 0

    def raw_link_set(d: dict, word: str) -> set[str]:
        key = (d["id"], norm_key(word))
        if key in link_cache:
            return link_cache[key]
        try:
            hits = lookup.lookup_exact(d["mdx_path"], word, str(index_dir))
        except Exception:
            hits = []
        html = "".join(h.get("html") or "" for h in hits)
        links = {norm_key(t) for t in _targets_from_html(html, norm_key(word))}
        link_cache[key] = links
        return links

    for cand in candidates:
        check()
        processed += 1
        source_d = cand["dict"]
        source_con = index_cons.get(source_d["id"])
        if source_con is None:
            continue
        # The seed may come from a ja_ja/ja_zh/dual dictionary; its
        # thesaurus relations are looked up independently, so the row keeps
        # the source dictionary's type while cards stay semantic.
        rel_d = None
        rel_con = None
        raw_targets: list[str] = []
        fanout = 0
        for th in thesauri:
            if index_cons.get(th["id"]) is None:
                continue
            try:
                hits = lookup.lookup_exact(
                    th["mdx_path"], cand["key"], str(index_dir)
                )
            except Exception:
                continue
            targets = _targets_from_html(
                "".join(h.get("html") or "" for h in hits), cand["norm"]
            )
            if 2 <= len(targets) <= MAX_FANOUT:
                rel_d = th
                rel_con = index_cons.get(th["id"])
                raw_targets = targets
                fanout = len(targets)
                break
        seed_links = {norm_key(t) for t in raw_targets}

        relations: dict[str, dict] = {}
        strong = 0
        if rel_d is not None:
            for target in raw_targets:
                if not _usable_word(target):
                    continue
                display = _resolve_key(rel_con, target)
                if not display or not _usable_word(display):
                    continue
                if not pos_filter.allowed(display):
                    continue
                tnorm = norm_key(display)
                if not tnorm or tnorm == cand["norm"] or tnorm in relations:
                    continue
                target_links = raw_link_set(rel_d, display)
                overlap = len(seed_links & target_links)
                reciprocal = cand["norm"] in target_links
                # A target in the same thesaurus cluster shares many outgoing
                # links; a category hub with one incidental link (e.g. a word
                # from another list) is dropped. Leaf entries with no links
                # are kept because there is nothing to compare.
                if target_links and overlap < 2 and not reciprocal:
                    continue
                quality = 1.0
                if target_links:
                    quality += min(overlap, 20) / 10.0
                    if reciprocal:
                        quality += 0.5
                cov = _coverage_for(freq_con, tnorm)
                export_dict, export_key = export_target(display)
                relations[tnorm] = {
                    "word": display,
                    "word_norm": tnorm,
                    "kind": "thesaurus",
                    "weight": round(_weight(fanout, cov, display) * quality, 6),
                    "coverage": cov,
                    "reading": _reading_for(rel_con, cache_con, display),
                    "dict_id": export_dict or rel_d["id"],
                    "key": export_key or display,
                }
                strong += 1
                if strong >= MAX_RELATIONS:
                    break

        # Word-family compounds from reference dictionaries. These are cheap
        # index range queries, not body scans.
        for ref in references:
            rcon = index_cons.get(ref["id"])
            if rcon is None:
                continue
            for mode in ("prefix", "suffix"):
                try:
                    if mode == "prefix":
                        keys = lookup.lookup_prefix(
                            ref["mdx_path"], cand["key"], str(index_dir), 8
                        )
                    else:
                        keys = lookup.lookup_suffix(
                            ref["mdx_path"], cand["key"], str(index_dir), 8
                        )
                except Exception:
                    continue
                for key in keys:
                    if not _usable_word(key):
                        continue
                    if not pos_filter.allowed(key):
                        continue
                    tnorm = norm_key(key)
                    if not tnorm or tnorm == cand["norm"] or tnorm in relations:
                        continue
                    cov = _coverage_for(freq_con, tnorm)
                    relations[tnorm] = {
                        "word": key,
                        "word_norm": tnorm,
                        "kind": "compound",
                        "weight": _weight(fanout, cov, key),
                        "coverage": cov,
                        "reading": _reading_for(rcon, cache_con, key),
                        "dict_id": ref["id"],
                        "key": key,
                    }

        if len(relations) < MIN_RELATIONS:
            continue
        ordered = sorted(
            relations.values(),
            key=lambda r: (-r["weight"], len(r["word"]), r["word_norm"]),
        )[:MAX_RELATIONS]
        seed = {
            "word": cand["key"],
            "word_norm": cand["norm"],
            "dict_id": source_d["id"],
            "tag": cand["type"],
            "grp": _dict_group(source_d),
            "coverage": cand.get("coverage"),
            "reading": _reading_for(source_con, cache_con, cand["key"]),
            "fanout": fanout,
            "relations": ordered,
        }
        prior = seeds.get(cand["norm"])
        if prior is None or len(ordered) > len(prior["relations"]):
            seeds[cand["norm"]] = seed
        progress("抽取词典关系", processed, max(1, total_candidates),
                 100.0 * processed / max(1, total_candidates))

    # Balance the pool across source dictionary types so the daily rotation
    # can actually show 类语/国语/日中/双解/… rather than a thesaurus-only list.
    by_type: dict[str, list[dict]] = {}
    for seed in seeds.values():
        by_type.setdefault(seed["tag"], []).append(seed)
    for rows in by_type.values():
        # Within a source type, surface the words shared by more dictionaries
        # first; the digest keeps the order stable across rebuilds.
        rows.sort(key=lambda s: (
            -int(s.get("coverage") or 0),
            _digest("pool", s["word_norm"]),
        ))
    seed_rows: list[dict] = []
    types = [t for t in _SOURCE_TYPES if by_type.get(t)]
    while types and len(seed_rows) < MAX_SEEDS:
        next_types = []
        for t in types:
            rows = by_type[t]
            if rows:
                seed_rows.append(rows.pop(0))
                if len(seed_rows) >= MAX_SEEDS:
                    break
                next_types.append(t)
        types = next_types
    if not seed_rows:
        raise ValueError("没有抽取到足够的词群关系；请确认类语词典与索引可用")

    # Fill the few seeds that lost a relation after de-duplication. Keep the
    # row useful without inventing a word list.
    if freq_con:
        freq_con.close()
    if cache_con:
        cache_con.close()
    for con in index_cons.values():
        if con:
            con.close()

    # Fingerprint after all index reads/upgrades so the produced pool is not
    # immediately stale relative to the indexes it was built from.
    signature = dict_signature(catalog_db, index_dir, data_dir)
    built_at = datetime.now().isoformat(timespec="seconds")
    version = _digest(signature, built_at, len(seed_rows))[:16]
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_suffix(".tmp")
    if tmp.exists():
        tmp.unlink()
    con = sqlite3.connect(tmp)
    try:
        con.execute("CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)")
        con.execute(
            "CREATE TABLE seeds("
            "id INTEGER PRIMARY KEY, word TEXT, word_norm TEXT UNIQUE, "
            "dict_id TEXT, tag TEXT, grp TEXT, coverage INTEGER, reading TEXT, "
            "fanout INTEGER, relation_count INTEGER)"
        )
        con.execute(
            "CREATE TABLE relations("
            "src_norm TEXT, word TEXT, word_norm TEXT, kind TEXT, weight REAL, "
            "coverage INTEGER, reading TEXT, dict_id TEXT, key TEXT, "
            "PRIMARY KEY(src_norm, word_norm, kind))"
        )
        total_relations = 0
        for idx, seed in enumerate(seed_rows, 1):
            check()
            relations = seed["relations"]
            con.execute(
                "INSERT INTO seeds(id, word, word_norm, dict_id, tag, grp, "
                "coverage, reading, fanout, relation_count) "
                "VALUES(?,?,?,?,?,?,?,?,?,?)",
                (
                    idx, seed["word"], seed["word_norm"], seed["dict_id"],
                    seed["tag"], seed["grp"], seed["coverage"],
                    seed["reading"], seed["fanout"], len(relations),
                ),
            )
            for rel in relations:
                con.execute(
                    "INSERT INTO relations(src_norm, word, word_norm, kind, "
                    "weight, coverage, reading, dict_id, key) "
                    "VALUES(?,?,?,?,?,?,?,?,?)",
                    (
                        seed["word_norm"], rel["word"], rel["word_norm"],
                        rel["kind"], rel["weight"], rel["coverage"],
                        rel["reading"], rel["dict_id"], rel["key"],
                    ),
                )
                total_relations += 1
            progress("写入词池", idx, len(seed_rows),
                     100.0 * idx / max(1, len(seed_rows)))
        meta = {
            "built_at": built_at,
            "signature": signature,
            "pool_version": version,
            "seeds": str(len(seed_rows)),
            "relations": str(total_relations),
        }
        con.executemany("INSERT INTO meta VALUES(?,?)", meta.items())
        con.execute("CREATE INDEX idx_rel_src ON relations(src_norm)")
        con.commit()
    except Exception:
        con.close()
        try:
            tmp.unlink()
        except OSError:
            pass
        raise
    con.close()
    # A short read (status/today) can hold the old file open on Windows.
    # Retry the atomic swap instead of failing an otherwise complete build.
    for attempt in range(12):
        try:
            tmp.replace(out)
            break
        except PermissionError:
            if attempt == 11:
                raise
            time.sleep(0.25)
    return {
        "seeds": len(seed_rows),
        "relations": total_relations,
        "built_at": built_at,
        "pool_version": version,
        "warnings": [],
    }


def _load_seed_rows(con: sqlite3.Connection) -> list[dict]:
    rows = con.execute(
        "SELECT id, word, word_norm, dict_id, tag, grp, coverage, reading, "
        "fanout, relation_count FROM seeds ORDER BY word_norm"
    ).fetchall()
    return [
        {
            "id": r[0], "word": r[1], "word_norm": r[2], "dict_id": r[3],
            "tag": r[4], "grp": r[5], "coverage": r[6], "reading": r[7],
            "fanout": r[8], "relation_count": r[9],
        }
        for r in rows
    ]


def _relation_rows(con: sqlite3.Connection, src_norm: str) -> list[dict]:
    rows = con.execute(
        "SELECT word, word_norm, kind, weight, coverage, reading, dict_id, key "
        "FROM relations WHERE src_norm = ? "
        "ORDER BY weight DESC, word_norm",
        (src_norm,),
    ).fetchall()
    return [
        {
            "word": r[0], "word_norm": r[1], "kind": r[2], "weight": r[3],
            "coverage": r[4], "reading": r[5], "dict_id": r[6], "key": r[7],
        }
        for r in rows
    ]


def _rank(day: str, rotation: int, *parts: Any) -> str:
    return _digest(day, rotation, *parts)


def _pick_cards(seed: dict, relations: list[dict], kind: str,
                day: str, rotation: int,
                exclude: set[str] | None = None) -> list[dict]:
    seen: set[str] = set(exclude or ())
    out: list[dict] = []
    counts: dict[str, int] = {}

    def add(rel: dict) -> None:
        if rel["word_norm"] in seen:
            return
        seen.add(rel["word_norm"])
        counts[rel["kind"]] = counts.get(rel["kind"], 0) + 1
        out.append({
            "word": rel["word"], "key": rel["key"] or rel["word"],
            "word_norm": rel["word_norm"], "kind": rel["kind"],
            "reading": rel["reading"], "coverage": rel["coverage"],
            "dict_id": rel["dict_id"], "source": "dictionary",
        })

    # Familiar rows lead with word-family compounds; new rows lead with
    # explicit thesaurus links. Keep a mix, then fill from anything left.
    limits = {"compound": 3, "thesaurus": 2} if kind == "familiar" else {
        "thesaurus": 4, "compound": 1
    }
    order = ("compound", "thesaurus") if kind == "familiar" else ("thesaurus", "compound")
    for k in order:
        rows = [r for r in relations if r["kind"] == k]
        rows.sort(key=lambda r: (-(r["weight"] or 0), _rank(
            day, rotation, seed["word_norm"], r["word_norm"])))
        for rel in rows:
            if len(out) >= 5:
                return out
            if counts.get(k, 0) >= limits[k]:
                continue
            add(rel)
    for rel in sorted(relations, key=lambda r: (-(r["weight"] or 0), _rank(
            day, rotation, seed["word_norm"], r["word_norm"]))):
        if len(out) >= 5:
            break
        add(rel)
    return out


def _pick_familiar(seeds: list[dict], day: str, rotation: int,
                   familiar_norms: list[str]) -> dict:
    if not seeds:
        raise ValueError("词池为空")
    by_norm = {s["word_norm"]: s for s in seeds}
    for word in familiar_norms:
        if word in by_norm:
            return by_norm[word]
    # No recent match: rotate the familiar row's source type too, then take
    # its highest-coverage word. Recents still win above, so personal
    # familiarity is not displaced.
    types = sorted({s["tag"] for s in seeds})
    if types:
        start = int(_digest(day, rotation, "familiar-type")[:8], 16) % len(types)
        for t in types[start:] + types[:start]:
            group = [s for s in seeds if s["tag"] == t]
            if group:
                return max(
                    group,
                    key=lambda s: (
                        int(s.get("coverage") or 0),
                        _rank(day, rotation, "familiar", s["word_norm"]),
                    ),
                )
    return max(
        seeds,
        key=lambda s: (int(s.get("coverage") or 0),
                       _rank(day, rotation, "familiar", s["word_norm"])),
    )


def _new_candidates(seeds: list[dict], fam: dict, day: str,
                    rotation: int) -> list[dict]:
    others = [s for s in seeds if s["id"] != fam["id"]]
    if not others:
        return []
    # Rotate the source dictionary type, not just the dictionary: a 类语 row
    # should be followed by 国语/日中/双解/… when the pool has them.
    types = sorted({s["tag"] for s in others if s["tag"] != fam["tag"]})
    if types:
        start = int(_digest(day, rotation, "type")[:8], 16) % len(types)
        ordered_types = types[start:] + types[:start]
        pool: list[dict] = []
        for t in ordered_types:
            group = [s for s in others if s["tag"] == t]
            group.sort(key=lambda s: (
                int(s.get("coverage") or 0) > int(fam.get("coverage") or 0),
                int(s.get("coverage") or 0),
                _rank(day, rotation, "new", s["word_norm"]),
            ))
            pool.extend(group)
        # Same-type fallback only after every other type has been tried.
        pool.extend(s for s in others if s["tag"] == fam["tag"])
        return pool
    others.sort(key=lambda s: (
        int(s.get("coverage") or 0) > int(fam.get("coverage") or 0),
        int(s.get("coverage") or 0),
        _rank(day, rotation, "new", s["word_norm"]),
    ))
    return others


def select_today(database: str | Path, day: str | None = None,
                 rotation: int = 0,
                 familiar: str | Iterable[str] | None = None) -> dict:
    """Return a deterministic 2×5 selection from a built pool."""
    database = Path(database)
    if not database.exists():
        raise FileNotFoundError(str(database))
    if day is None or not _DAY_RE.match(day):
        day = date.today().isoformat()
    try:
        rotation = max(0, min(9999, int(rotation)))
    except (TypeError, ValueError):
        rotation = 0
    if isinstance(familiar, str):
        familiar_words = [w.strip() for w in familiar.split(",") if w.strip()]
    else:
        familiar_words = [str(w).strip() for w in (familiar or []) if str(w).strip()]
    familiar_words = familiar_words[:MAX_FAMILIAR]
    familiar_norms = [norm_key(w) for w in familiar_words if norm_key(w)]

    con = _open_ro(database)
    if con is None:
        raise ValueError("无法读取今日词单")
    try:
        meta = dict(con.execute("SELECT k, v FROM meta"))
        seeds = _load_seed_rows(con)
        usable = []
        rels_by_norm: dict[str, list[dict]] = {}
        for seed in seeds:
            rels = _relation_rows(con, seed["word_norm"])
            if len(rels) >= 5:
                rels_by_norm[seed["word_norm"]] = rels
                usable.append(seed)
        fam = _pick_familiar(usable, day, rotation, familiar_norms)
        fam_cards = _pick_cards(
            fam, rels_by_norm.get(fam["word_norm"], []), "familiar",
            day, rotation,
        )
        rows = []
        if len(fam_cards) >= 5:
            rows.append({
                "kind": "familiar",
                "seed": {
                    "word": fam["word"], "word_norm": fam["word_norm"],
                    "tag": fam["tag"], "grp": fam["grp"],
                    "coverage": fam["coverage"], "reading": fam["reading"],
                },
                "words": fam_cards[:5],
            })
        used = {fam["word_norm"]}
        used.update(w["word_norm"] for w in fam_cards)
        # The second row must not repeat the first row's cards. Trying more
        # than one seed keeps the 2×5 grid meaningful when a pool has
        # overlapping thesaurus clusters.
        for seed in _new_candidates(usable, fam, day, rotation):
            if seed["word_norm"] in used:
                continue
            cards = _pick_cards(
                seed, rels_by_norm.get(seed["word_norm"], []), "new",
                day, rotation, exclude=used,
            )
            if len(cards) < 5:
                continue
            rows.append({
                "kind": "new",
                "seed": {
                    "word": seed["word"], "word_norm": seed["word_norm"],
                    "tag": seed["tag"], "grp": seed["grp"],
                    "coverage": seed["coverage"], "reading": seed["reading"],
                },
                "words": cards[:5],
            })
            break
        if not rows:
            raise ValueError("今日词单没有足够的词群关系")
        result = {
            "ready": True,
            "day": day,
            "rotation": rotation,
            "built_at": meta.get("built_at"),
            "pool_version": meta.get("pool_version"),
            "clusters": rows,
        }
        return result
    finally:
        con.close()


def explore(database: str | Path, source_type: str = "", query: str = "",
            offset: int = 0, limit: int = 12) -> dict:
    """Paginated seed rows for the thesaurus/word-cluster explorer.

    Unlike today(), the explorer is not capped at 10 cards: each row carries
    all of the seed's relations, and callers page by seed rows. Filtering is
    over the seed and its related words; the pool already has POS/overlap
    filtering and multi-type source labels.
    """
    database = Path(database)
    if not database.exists():
        raise FileNotFoundError(str(database))
    try:
        offset = max(0, int(offset))
    except (TypeError, ValueError):
        offset = 0
    try:
        limit = max(1, min(12, int(limit)))
    except (TypeError, ValueError):
        limit = 12
    source_type = (source_type or "").strip()
    qnorm = norm_key(query or "")
    con = _open_ro(database)
    if con is None:
        raise ValueError("无法读取词群池")
    try:
        meta = dict(con.execute("SELECT k, v FROM meta"))
        seeds = _load_seed_rows(con)
        type_counts: dict[str, int] = {}
        rows: list[dict] = []
        for seed in seeds:
            type_counts[seed["tag"]] = type_counts.get(seed["tag"], 0) + 1
            if source_type and seed["tag"] != source_type:
                continue
            rels = _relation_rows(con, seed["word_norm"])
            if qnorm:
                # Kana-only queries are word/reading lookups, not arbitrary
                # substring probes: なる should reach 成る/鳴る but not
                # 金が唸る (かねがうなる) or 女類 (おんなるい). Kanji/mixed
                # queries keep substring matching so 来る finds 大暑来る.
                kana_only = not any("㐀" <= ch <= "鿿" for ch in qnorm)
                kana_prefix = kana_only and len(qnorm) >= 3

                def reading_match(reading: str | None, exact: bool = False) -> bool:
                    reading = norm_key(reading or "")
                    if not reading:
                        return False
                    if exact:
                        return qnorm == reading
                    return reading.startswith(qnorm) if kana_prefix else qnorm == reading

                def word_match(word_norm: str, reading: str | None) -> bool:
                    if not kana_only:
                        return qnorm in word_norm
                    if kana_prefix:
                        return word_norm.startswith(qnorm) or reading_match(reading)
                    return word_norm == qnorm or reading_match(reading)

                seed_hit = word_match(seed["word_norm"], seed.get("reading"))
                seed_exact = qnorm == seed["word_norm"] or (
                    kana_only and reading_match(seed.get("reading"), exact=True)
                )
                rel_exact = [
                    r for r in rels
                    if qnorm == r["word_norm"] or (
                        kana_only and reading_match(r.get("reading"), exact=True)
                    )
                ]
                matched = [
                    r for r in rels
                    if word_match(r["word_norm"], r.get("reading"))
                ]
                if not seed_hit and not matched:
                    continue
                # A seed match keeps the whole word group; looking up a
                # related word shows only the matching cards, not unrelated
                # neighbours from that group. Exact word/reading matches win
                # over prefix matches, so a kana query behaves like a
                # dictionary query instead of matching every longer word.
                if seed_exact:
                    words = rels
                elif rel_exact:
                    words = rel_exact
                elif seed_hit:
                    words = rels
                else:
                    words = matched
            else:
                words = rels
            rows.append({"seed": seed, "words": words})
        # Interleave dictionary types so the first exploration page shows
        # breadth rather than a block of one type; the type filter narrows it.
        order = {t: i for i, t in enumerate(_SOURCE_TYPES)}
        by_type: dict[str, list[dict]] = {}
        for row in rows:
            by_type.setdefault(row["seed"]["tag"], []).append(row)
        for group in by_type.values():
            group.sort(key=lambda row: (
                -(int(row["seed"].get("coverage") or 0)),
                row["seed"]["word_norm"],
            ))
        ordered: list[dict] = []
        types = sorted(by_type, key=lambda t: (order.get(t, len(order)), t))
        while types and len(ordered) < len(rows):
            left = []
            for t in types:
                group = by_type[t]
                if group:
                    ordered.append(group.pop(0))
                    left.append(t)
            types = left
        rows = ordered
        total = len(rows)
        page = rows[offset:offset + limit]
        # Do not expose the internal numeric seed id.
        for row in page:
            row["seed"] = {
                "word": row["seed"]["word"],
                "word_norm": row["seed"]["word_norm"],
                "tag": row["seed"]["tag"],
                "grp": row["seed"]["grp"],
                "coverage": row["seed"]["coverage"],
                "reading": row["seed"]["reading"],
            }
        return {
            "ready": True,
            "total": total,
            "offset": offset,
            "limit": limit,
            "types": type_counts,
            "built_at": meta.get("built_at"),
            "pool_version": meta.get("pool_version"),
            "rows": page,
        }
    finally:
        con.close()


def _live_candidates(
    query: str,
    thesauri: list[dict],
    index_cons: dict[str, sqlite3.Connection | None],
    cache_con: sqlite3.Connection | None,
) -> list[tuple[int, str]]:
    """Resolve a query to headword candidates by word, reading and inflection.

    The pool stores written words, so a kana-only query such as せつない would
    otherwise never reach 切ない. Candidate order is deliberate: exact query;
    for kana queries the per-dictionary reading indexes, otherwise deinflected
    forms; then the shared reading cache. Nothing here scans entry bodies.
    """
    q = (query or "").strip()
    qnorm = norm_key(q)
    if not qnorm:
        return []
    out: list[tuple[int, str]] = []
    seen: set[str] = set()

    def add(word: str | None, rank: int) -> None:
        word = (word or "").strip()
        norm = norm_key(word)
        if not norm or norm in seen:
            return
        seen.add(norm)
        out.append((rank, word))

    add(q, 0)

    def add_deinflections() -> None:
        try:
            forms = deinflect(q)
        except Exception:
            return
        # Fewer rewrite steps are a better grammatical fit: 切なく should
        # prefer 切ない (one step) over the suffix-engine's 切る (two steps).
        forms = sorted(
            forms,
            key=lambda item: (len(item.get("trace") or []), item.get("word") or ""),
        )
        for item in forms:
            add(item.get("word"), 1)

    def add_readings() -> None:
        for th in thesauri:
            con = index_cons.get(th["id"])
            if con is None:
                continue
            try:
                rows = con.execute(
                    "SELECT key FROM readings WHERE reading_norm = ? LIMIT 20",
                    (qnorm,),
                ).fetchall()
            except sqlite3.DatabaseError:
                rows = []
            for (key,) in rows:
                add(key, 2)

    # For a kana-only query the reading index is the direct path
    # (せつない → 切ない); deinflection would otherwise try せつる first.
    if any("㐀" <= ch <= "鿿" for ch in q):
        add_deinflections()
        add_readings()
    else:
        add_readings()
        add_deinflections()
    if cache_con is not None:
        try:
            rows = cache_con.execute(
                "SELECT word FROM readings_cache WHERE reading = ? LIMIT 20",
                (qnorm,),
            ).fetchall()
        except sqlite3.DatabaseError:
            rows = []
        for (word,) in rows:
            add(word, 3)
    return out


def live_explore(
    data_dir: str | Path,
    index_dir: str | Path,
    catalog_db: str | Path,
    query: str,
    unidic_dir: str | None = None,
    mecabrc_dir: str | None = None,
    backend: str = "auto",
    max_rows: int = 1,
) -> dict:
    """Search the enabled thesaurus dictionaries for a word on demand.

    The daily pool samples only a few hundred seeds; a search for an arbitrary
    word (or its kana reading) often falls outside it. This live path reuses
    the same link extraction/overlap filtering as the pool build for just the
    matching headword, without writing a new pool or scanning the dictionary.
    """
    q = (query or "").strip()
    result = {"query": q, "rows": [], "live": False}
    if not q:
        return result
    try:
        max_rows = max(1, min(5, int(max_rows)))
    except (TypeError, ValueError):
        max_rows = 1

    dicts = _enabled_dicts(catalog_db)
    thesauri = [d for d in dicts if "thesaurus" in (d.get("tags") or [])]
    if not thesauri:
        return result

    index_cons: dict[str, sqlite3.Connection | None] = {}
    for th in thesauri:
        try:
            db = ensure_key_index(th["mdx_path"], str(index_dir))
            index_cons[th["id"]] = _open_ro(db)
        except Exception:
            index_cons[th["id"]] = None
    freq_con = _open_ro(Path(data_dir) / "frequency.db")
    cache_con = _open_ro(Path(data_dir) / "readings_cache.db")
    pos_filter = _PosFilter(unidic_dir, mecabrc_dir, backend)
    link_cache: dict[tuple[str, str], set[str]] = {}

    def raw_links(d: dict, word: str) -> set[str]:
        key = (d["id"], norm_key(word))
        if key in link_cache:
            return link_cache[key]
        try:
            hits = lookup.lookup_exact(d["mdx_path"], word, str(index_dir))
        except Exception:
            hits = []
        links = {
            norm_key(t) for t in _targets_from_html(
                "".join(h.get("html") or "" for h in hits), norm_key(word)
            )
        }
        link_cache[key] = links
        return links

    def build_row(candidate: str) -> dict | None:
        best: dict | None = None
        best_quality = float("-inf")
        valid = 0
        for th in thesauri:
            con = index_cons.get(th["id"])
            if con is None:
                continue
            try:
                hits = lookup.lookup_exact(
                    th["mdx_path"], candidate, str(index_dir)
                )
            except Exception:
                continue
            html = "".join(h.get("html") or "" for h in hits)
            if not html:
                continue
            seed_key = _resolve_key(con, candidate)
            if not seed_key:
                continue
            seed_norm = norm_key(seed_key)
            raw_targets = _targets_from_html(html, seed_norm)
            if not (2 <= len(raw_targets) <= MAX_FANOUT):
                continue
            seed_links = {norm_key(t) for t in raw_targets}
            relations: dict[str, dict] = {}
            strong = 0
            for target in raw_targets:
                if not _usable_word(target):
                    continue
                display = _resolve_key(con, target)
                if not display or not _usable_word(display):
                    continue
                # Numbered headings (e.g. "0_凡例") are navigation, not words.
                if re.search(r"[0-9_]", display):
                    continue
                if not pos_filter.allowed(display):
                    continue
                tnorm = norm_key(display)
                if not tnorm or tnorm == seed_norm or tnorm in relations:
                    continue
                target_links = raw_links(th, display)
                overlap = len(seed_links & target_links)
                reciprocal = seed_norm in target_links
                if target_links and overlap < 2 and not reciprocal:
                    continue
                quality = 1.0
                if target_links:
                    quality += min(overlap, 20) / 10.0
                    if reciprocal:
                        quality += 0.5
                cov = _coverage_for(freq_con, tnorm)
                relations[tnorm] = {
                    "word": display,
                    "word_norm": tnorm,
                    "kind": "thesaurus",
                    "weight": round(
                        _weight(len(raw_targets), cov, display) * quality, 6
                    ),
                    "coverage": cov,
                    "reading": _reading_for(con, cache_con, display),
                    "dict_id": th["id"],
                    "key": display,
                }
                strong += 1
                if strong >= MAX_RELATIONS:
                    break
            if len(relations) < MIN_RELATIONS:
                continue
            ordered = sorted(
                relations.values(),
                key=lambda r: (-r["weight"], len(r["word"]), r["word_norm"]),
            )
            row = {
                "seed": {
                    "word": seed_key,
                    "word_norm": seed_norm,
                    "tag": _dict_tag(th),
                    "grp": _dict_group(th),
                    "coverage": _coverage_for(freq_con, seed_norm),
                    "reading": _reading_for(con, cache_con, seed_key),
                },
                "words": ordered,
                "live": True,
            }
            # Prefer entries where most links survive the adjective/word
            # filter (a focused group) over broad multi-sense entries full of
            # category/navigation links.
            quality = len(ordered) - len(raw_targets) * 0.25
            if quality > best_quality:
                best_quality = quality
                best = row
            valid += 1
            if valid >= 2:
                break
        return best

    try:
        qnorm = norm_key(q)
        candidates = _live_candidates(q, thesauri, index_cons, cache_con)
        rows: list[dict] = []
        seen: set[str] = set()
        for _rank, candidate in candidates[:max(3, max_rows * 2)]:
            row = build_row(candidate)
            if not row:
                continue
            norm = row["seed"]["word_norm"]
            if norm in seen:
                continue
            seen.add(norm)
            rows.append(row)

        def row_score(row: dict) -> float:
            seed = row["seed"]
            score = 0.0
            if seed["word_norm"] == qnorm:
                score += 4.0
            reading = norm_key(seed.get("reading") or "")
            if reading and reading == qnorm:
                score += 3.0
            if any("㐀" <= ch <= "鿿" for ch in seed["word"]):
                score += 1.0
            score += min(int(seed.get("coverage") or 0), 30) / 100.0
            score += len(row["words"]) / 1000.0
            return score

        rows.sort(key=row_score, reverse=True)
        deduped: list[dict] = []
        for row in rows:
            words = {w["word_norm"] for w in row["words"]}
            if any(
                len(words & {w["word_norm"] for w in other["words"]})
                / max(1, len(words | {w["word_norm"] for w in other["words"]}))
                >= 0.6
                for other in deduped
            ):
                continue
            deduped.append(row)
            if len(deduped) >= max_rows:
                break
        result["rows"] = deduped
        result["live"] = bool(deduped)
        return result
    finally:
        if freq_con is not None:
            freq_con.close()
        if cache_con is not None:
            cache_con.close()
        for con in index_cons.values():
            if con is not None:
                con.close()
