from __future__ import annotations

import bisect
import os
import queue
import shutil
import sqlite3
import struct
import threading
import time
from collections import OrderedDict
from pathlib import Path

from mdict_utils.base.readmdict import MDD, MDX

from .identity import dict_id_for
from .japanese import norm_key

_BLOCK_CACHE_SIZE = 24
INDEX_SCHEMA_VERSION = 3
_LEGACY_COPY_SYNC_LIMIT = 8 * 1024 * 1024
_MAINTENANCE_QUEUE: "queue.Queue[tuple[str, str, str | None]]" = queue.Queue()
_MAINTENANCE_LOCK = threading.Lock()
_MAINTENANCE_STARTED = False
_MAINTENANCE_PENDING: set[tuple[str, str]] = set()


class LazyMDict:
    """Random-access reader for .mdx/.mdd.

    Parses only header + key list up front; record blocks are decoded on
    demand and LRU-cached, so large resource files (hundreds of MB) never
    need a full scan or full export.
    """

    def __init__(self, path: str | Path):
        self.path = Path(path)
        suffix = self.path.suffix.lower()
        self.is_mdd = suffix == ".mdd"
        self._md = MDD(str(self.path)) if self.is_mdd else MDX(str(self.path))
        self._encoding = self._md._encoding or "UTF-8"
        self._blocks = self._build_block_table()
        self._block_starts = [b[2] for b in self._blocks]
        self._total_decompressed = (
            self._blocks[-1][2] + self._blocks[-1][3] if self._blocks else 0
        )
        self._key_offsets: dict[bytes, list[tuple[int, int]]] = {}
        self._key_offsets_lower: dict[bytes, list[tuple[int, int]]] = {}
        key_list = self._md._key_list
        for i, (start, key_bytes) in enumerate(key_list):
            end = (
                key_list[i + 1][0]
                if i + 1 < len(key_list)
                else self._total_decompressed
            )
            span = (start, end)
            self._key_offsets.setdefault(key_bytes, []).append(span)
            if self.is_mdd:
                self._key_offsets_lower.setdefault(key_bytes.lower(), []).append(span)
        self._cache: OrderedDict[int, bytes] = OrderedDict()

    def _build_block_table(self) -> list[tuple[int, int, int, int]]:
        """(file_pos, compressed_size, decompressed_start, decompressed_size)."""
        md = self._md
        blocks = []
        with open(md._fname, "rb") as f:
            if md._version >= 3:
                f.seek(md._record_block_offset)
                num_blocks = struct.unpack(">i", f.read(4))[0]
                f.read(md._number_width)
                pos = md._record_block_offset + 4 + md._number_width
                cum = 0
                for _ in range(num_blocks):
                    decomp, comp = struct.unpack(">ii", f.read(8))
                    blocks.append((pos, comp, cum, decomp))
                    pos += comp
                    cum += decomp
            else:
                nw = md._number_width
                fmt = ">Q" if nw == 8 else ">I"
                f.seek(md._record_block_offset)
                nums = [struct.unpack(fmt, f.read(nw))[0] for _ in range(4)]
                num_blocks, _, info_size, _ = nums
                infos = [
                    struct.unpack(fmt + fmt[1:], f.read(nw * 2))
                    for _ in range(num_blocks)
                ]
                pos = md._record_block_offset + 4 * nw + info_size
                cum = 0
                for comp, decomp in infos:
                    blocks.append((pos, comp, cum, decomp))
                    pos += comp
                    cum += decomp
        return blocks

    def _read_block(self, block_idx: int) -> bytes:
        if block_idx in self._cache:
            self._cache.move_to_end(block_idx)
            return self._cache[block_idx]
        pos, comp, _, decomp = self._blocks[block_idx]
        with open(self._md._fname, "rb") as f:
            f.seek(pos)
            data = self._md._decode_block(f.read(comp), decomp)
        self._cache[block_idx] = data
        if len(self._cache) > _BLOCK_CACHE_SIZE:
            self._cache.popitem(last=False)
        return data

    def _read_range(self, start: int, end: int) -> bytes:
        idx = bisect.bisect_right(self._block_starts, start) - 1
        if idx < 0:
            raise KeyError(f"offset {start} out of range")
        block = self._read_block(idx)
        cum = self._blocks[idx][2]
        return block[start - cum : end - cum]

    def _encode_key(self, key: str) -> bytes:
        # readmdict normalizes all key texts to UTF-8 in _key_list
        return key.encode("utf-8")

    def key_bytes_list(self) -> list[bytes]:
        return [k for _, k in self._md._key_list]

    def keys(self) -> list[str]:
        return [k.decode("utf-8", errors="replace") for _, k in self._md._key_list]

    def __len__(self) -> int:
        return len(self._md._key_list)

    def get_raw(self, key: str) -> list[bytes]:
        """All record payloads for a key (mdx allows duplicate keys)."""
        spans = self._key_offsets.get(self._encode_key(key))
        if not spans:
            return []
        return [self._read_range(s, e) for s, e in spans]

    def get_html(self, key: str) -> list[str]:
        if self.is_mdd:
            raise TypeError("get_html on a resource (.mdd) file")
        out = []
        for data in self.get_raw(key):
            text = data.decode(self._encoding, errors="ignore").strip("\x00")
            out.append(text)
        return out

    def get_resource(self, name: str) -> bytes | None:
        """Fetch a resource from .mdd by name, tolerant of path separators."""
        if not self.is_mdd:
            raise TypeError("get_resource on a text (.mdx) file")
        name = name.replace("/", "\\").lstrip("\\")
        candidates = [
            "\\" + name,
            name,
            "\\" + name.lower(),
            name.lower(),
        ]
        for cand in candidates:
            encoded = self._encode_key(cand)
            spans = self._key_offsets.get(encoded) or self._key_offsets_lower.get(
                encoded.lower()
            )
            if spans:
                s, e = spans[0]
                return self._read_range(s, e)
        return None

    def header_info(self) -> dict:
        h = self._md.header
        def dec(k: bytes) -> str:
            v = h.get(k, b"")
            return v.decode(self._encoding, errors="replace").strip("\x00")
        return {
            "title": dec(b"Title"),
            "description": dec(b"Description"),
            "num_entries": len(self),
            "version": self._md._version,
        }


_INDEX_LOCKS: dict[str, threading.Lock] = {}
_INDEX_LOCKS_LOCK = threading.Lock()


def _lock_for(path: Path) -> threading.Lock:
    key = str(path.resolve())
    with _INDEX_LOCKS_LOCK:
        return _INDEX_LOCKS.setdefault(key, threading.Lock())


def index_path_for(mdx_path: str | Path, index_dir: str | Path) -> Path:
    """Stable per-source index name (never collides on same-stem mdx files)."""
    return Path(index_dir) / f"{dict_id_for(mdx_path)}.keys.db"


def legacy_index_path_for(mdx_path: str | Path, index_dir: str | Path) -> Path:
    return Path(index_dir) / (Path(mdx_path).stem + ".keys.db")


def _meta_of(db_path: Path) -> dict:
    if not db_path.exists():
        return {}
    try:
        con = sqlite3.connect(db_path)
        try:
            return dict(con.execute("SELECT k, v FROM meta"))
        finally:
            con.close()
    except sqlite3.DatabaseError:
        return {}


def _index_is_current(db_path: Path, mdx_path: Path) -> bool:
    meta = _meta_of(db_path)
    try:
        st = mdx_path.stat()
    except OSError:
        return False
    return (
        meta.get("source_path") == str(mdx_path.resolve())
        and meta.get("source_mtime") == str(st.st_mtime)
        and meta.get("source_size") == str(st.st_size)
    )


def _index_schema_version(db_path: str | Path) -> int:
    try:
        return int(_meta_of(Path(db_path)).get("schema_version", "0") or 0)
    except (TypeError, ValueError):
        return 0


def _index_has_reverse(db_path: str | Path) -> bool:
    p = Path(db_path)
    if not p.exists():
        return False
    try:
        con = sqlite3.connect(f"{p.resolve().as_uri()}?mode=ro", uri=True)
        try:
            cols = {
                row[1] for row in con.execute("PRAGMA table_info(keys)")
            }
        finally:
            con.close()
    except sqlite3.DatabaseError:
        return False
    return "key_rev" in cols and "key_norm_rev" in cols


def _upgrade_temp_path(db_path: Path) -> Path:
    return db_path.with_name(
        f"{db_path.name}.{os.getpid()}.{threading.get_ident()}.v3.tmp"
    )


def upgrade_index_schema(
    db_path: str | Path,
    dest_path: str | Path | None = None,
    progress=None,
    cancel=None,
) -> dict:
    """Copy/upgrade a key index to schema v3 (reverse-key columns).

    The source is left untouched unless ``dest_path`` is omitted, in which
    case an atomic temp-file replace is used. Existing ``readings`` rows and
    meta identity fields are preserved. Suffix lookups fall back to the old
    LIKE scan until this finishes.
    """
    src = Path(db_path)
    dst = Path(dest_path) if dest_path else src
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = _upgrade_temp_path(dst)
    try:
        tmp.unlink()
    except OSError:
        pass
    old = sqlite3.connect(f"{src.resolve().as_uri()}?mode=ro", uri=True)
    con = sqlite3.connect(tmp)
    try:
        con.execute("PRAGMA journal_mode=OFF")
        con.execute("PRAGMA synchronous=OFF")
        con.execute(
            "CREATE TABLE keys(key TEXT, key_norm TEXT, idx INTEGER, "
            "key_rev TEXT, key_norm_rev TEXT, PRIMARY KEY(key, idx))"
        )
        con.execute("CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)")
        total = old.execute("SELECT COUNT(*) FROM keys").fetchone()[0]
        done = 0
        rows = []
        for key, key_norm, idx in old.execute("SELECT key, key_norm, idx FROM keys"):
            kn = key_norm or norm_key(key or "")
            rows.append((key, kn, idx, (key or "")[::-1], kn[::-1]))
            done += 1
            if len(rows) >= 20000:
                if cancel is not None:
                    cancel()
                con.executemany("INSERT OR REPLACE INTO keys VALUES(?,?,?,?,?)", rows)
                rows = []
                if progress is not None:
                    progress(done, total)
        if rows:
            con.executemany("INSERT OR REPLACE INTO keys VALUES(?,?,?,?,?)", rows)
        con.execute("CREATE INDEX idx_keys_norm ON keys(key_norm)")
        con.execute("CREATE INDEX idx_keys_rev ON keys(key_rev)")
        con.execute("CREATE INDEX idx_keys_norm_rev ON keys(key_norm_rev)")
        meta = dict(old.execute("SELECT k, v FROM meta"))
        meta["schema_version"] = str(INDEX_SCHEMA_VERSION)
        con.executemany("INSERT OR REPLACE INTO meta VALUES(?,?)", meta.items())
        has_readings = old.execute(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'"
        ).fetchone()
        if has_readings:
            con.execute(
                "CREATE TABLE readings(key TEXT PRIMARY KEY, reading_norm TEXT)"
            )
            con.executemany(
                "INSERT OR REPLACE INTO readings VALUES(?,?)",
                old.execute("SELECT key, reading_norm FROM readings"),
            )
            con.execute(
                "CREATE INDEX idx_readings_norm ON readings(reading_norm)"
            )
        con.commit()
    except Exception:
        con.close()
        old.close()
        try:
            tmp.unlink()
        except OSError:
            pass
        raise
    con.close()
    old.close()
    _replace_with_retry(tmp, dst)
    if progress is not None:
        progress(total, total)
    return {"db_path": str(dst), "entries": total, "schema_version": INDEX_SCHEMA_VERSION}


def _maintenance_worker() -> None:
    while True:
        src, dst, source = _MAINTENANCE_QUEUE.get()
        key = (src, dst)
        try:
            src_p = Path(src)
            dst_p = Path(dst) if dst else src_p
            if source and src_p.exists() and not _index_is_current(
                src_p, Path(source)
            ):
                continue
            if not dst_p.exists():
                if src_p.stat().st_size <= _LEGACY_COPY_SYNC_LIMIT:
                    tmp = dst_p.with_name(
                        f"{dst_p.name}.{os.getpid()}.{threading.get_ident()}.copy.tmp"
                    )
                    shutil.copy2(src_p, tmp)
                    _replace_with_retry(tmp, dst_p)
                else:
                    upgrade_index_schema(src_p, dst_p)
            elif _index_schema_version(dst_p) < INDEX_SCHEMA_VERSION:
                upgrade_index_schema(dst_p)
        except (OSError, sqlite3.DatabaseError, ValueError):
            pass
        finally:
            with _MAINTENANCE_LOCK:
                _MAINTENANCE_PENDING.discard(key)
            _MAINTENANCE_QUEUE.task_done()


def _schedule_index_maintenance(
    src: Path, dst: Path | None = None, source: Path | None = None
) -> None:
    global _MAINTENANCE_STARTED
    key = (str(src), str(dst) if dst else "")
    with _MAINTENANCE_LOCK:
        if key in _MAINTENANCE_PENDING:
            return
        _MAINTENANCE_PENDING.add(key)
        if not _MAINTENANCE_STARTED:
            threading.Thread(target=_maintenance_worker, daemon=True).start()
            _MAINTENANCE_STARTED = True
    _MAINTENANCE_QUEUE.put(
        (key[0], key[1], str(source) if source else "")
    )


def _copy_readings(old_db: Path, new_con: sqlite3.Connection) -> int:
    if not old_db.exists():
        return 0
    try:
        old = sqlite3.connect(f"{old_db.resolve().as_uri()}?mode=ro", uri=True)
    except sqlite3.DatabaseError:
        return 0
    try:
        has = old.execute(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'"
        ).fetchone()
        if not has:
            return 0
        new_con.execute(
            "CREATE TABLE IF NOT EXISTS readings(key TEXT PRIMARY KEY, reading_norm TEXT)"
        )
        copied = 0
        for key, reading in old.execute("SELECT key, reading_norm FROM readings"):
            if new_con.execute(
                "SELECT 1 FROM keys WHERE key=? LIMIT 1", (key,)
            ).fetchone():
                new_con.execute(
                    "INSERT OR REPLACE INTO readings VALUES(?,?)", (key, reading)
                )
                copied += 1
        new_con.execute(
            "CREATE INDEX IF NOT EXISTS idx_readings_norm ON readings(reading_norm)"
        )
        return copied
    except sqlite3.DatabaseError:
        return 0
    finally:
        old.close()


def _replace_with_retry(tmp: Path, db_path: Path) -> None:
    for attempt in range(8):
        try:
            os.replace(tmp, db_path)
            return
        except PermissionError:
            time.sleep(0.05 * (attempt + 1))
    os.replace(tmp, db_path)


def build_key_index(
    mdx_path: str | Path,
    db_path: str | Path,
    progress=None,
    cancel=None,
    readings_from: str | Path | None = None,
) -> dict:
    """Build a SQLite index of headwords only (no HTML bodies).

    ``progress(done,total)`` is called in 20k batches; ``cancel()`` may raise.
    Existing readings rows for surviving keys are copied from ``readings_from``.
    """
    mdx_path = Path(mdx_path)
    db_path = Path(db_path)
    db_path.parent.mkdir(parents=True, exist_ok=True)
    reader = LazyMDict(mdx_path)
    tmp = db_path.with_name(
        f"{db_path.name}.{os.getpid()}.{threading.get_ident()}.tmp"
    )
    try:
        if tmp.exists():
            tmp.unlink()
    except OSError:
        pass
    con = sqlite3.connect(tmp)
    try:
        con.execute("PRAGMA journal_mode=OFF")
        con.execute("PRAGMA synchronous=OFF")
        con.execute(
            "CREATE TABLE keys(key TEXT, key_norm TEXT, idx INTEGER, "
            "key_rev TEXT, key_norm_rev TEXT, PRIMARY KEY(key, idx))"
        )
        con.execute("CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)")
        rows = []
        seen: dict[str, int] = {}
        total = len(reader._md._key_list)
        done = 0
        for _, kb in reader._md._key_list:
            key = kb.decode("utf-8", errors="replace")
            idx = seen.get(key, 0)
            seen[key] = idx + 1
            kn = norm_key(key)
            rows.append((key, kn, idx, key[::-1], kn[::-1]))
            done += 1
            if len(rows) >= 20000:
                if cancel is not None:
                    cancel()
                con.executemany(
                    "INSERT OR REPLACE INTO keys VALUES(?,?,?,?,?)", rows
                )
                rows = []
                if progress is not None:
                    progress(done, total)
        if rows:
            con.executemany("INSERT OR REPLACE INTO keys VALUES(?,?,?,?,?)", rows)
        con.execute("CREATE INDEX idx_keys_norm ON keys(key_norm)")
        con.execute("CREATE INDEX idx_keys_rev ON keys(key_rev)")
        con.execute("CREATE INDEX idx_keys_norm_rev ON keys(key_norm_rev)")
        st = mdx_path.stat()
        con.executemany(
            "INSERT INTO meta VALUES(?,?)",
            [
                ("source_path", str(mdx_path.resolve())),
                ("source_mtime", str(st.st_mtime)),
                ("source_size", str(st.st_size)),
                ("num_entries", str(len(reader))),
                ("schema_version", str(INDEX_SCHEMA_VERSION)),
            ],
        )
        copied = _copy_readings(Path(readings_from), con) if readings_from else 0
        con.commit()
    finally:
        con.close()
    _replace_with_retry(tmp, db_path)
    if progress is not None:
        progress(total, total)
    return {"db_path": str(db_path), "num_entries": len(reader), "readings_copied": copied}


def ensure_key_index(
    mdx_path: str | Path,
    index_dir: str | Path,
    progress=None,
    cancel=None,
) -> Path:
    mdx_path = Path(mdx_path)
    db_path = index_path_for(mdx_path, index_dir)
    legacy = legacy_index_path_for(mdx_path, index_dir)
    lock = _lock_for(db_path)
    with lock:
        if db_path.exists() and _index_is_current(db_path, mdx_path):
            return db_path
        if not db_path.exists() and legacy.exists() and _index_is_current(legacy, mdx_path):
            # Copy (do not rename) so rollback can keep using the legacy file.
            # Small indexes copy synchronously (tests/first run); large ones
            # keep using the legacy file while a background worker upgrades,
            # so a 181MB copy never blocks the first search.
            try:
                size = legacy.stat().st_size
            except OSError:
                size = 0
            if size <= _LEGACY_COPY_SYNC_LIMIT:
                tmp = db_path.with_name(f"{db_path.name}.{os.getpid()}.migrate.tmp")
                try:
                    shutil.copy2(legacy, tmp)
                    _replace_with_retry(tmp, db_path)
                except OSError:
                    try:
                        tmp.unlink()
                    except OSError:
                        pass
                if db_path.exists() and _index_is_current(db_path, mdx_path):
                    if _index_schema_version(db_path) < INDEX_SCHEMA_VERSION:
                        _schedule_index_maintenance(db_path)
                    return db_path
            else:
                _schedule_index_maintenance(legacy, db_path, mdx_path)
                return legacy
        old = db_path if db_path.exists() else (legacy if legacy.exists() else None)
        build_key_index(
            mdx_path, db_path, progress=progress, cancel=cancel,
            readings_from=old,
        )
        return db_path


def ensure_reverse_index(mdx_path: str | Path, index_dir: str | Path) -> Path:
    """Return the best available index and schedule a v3 reverse upgrade.

    Suffix queries fall back to LIKE while the background worker upgrades;
    subsequent queries use the reverse-key range.
    """
    mdx_path = Path(mdx_path)
    db_path = ensure_key_index(mdx_path, index_dir)
    if not _index_has_reverse(db_path):
        dest = None if db_path == index_path_for(mdx_path, index_dir) else index_path_for(mdx_path, index_dir)
        _schedule_index_maintenance(db_path, dest, mdx_path)
    return db_path


def open_index(db_path: str | Path) -> sqlite3.Connection:
    con = sqlite3.connect(f"{Path(db_path).resolve().as_uri()}?mode=ro", uri=True)
    con.row_factory = sqlite3.Row
    return con