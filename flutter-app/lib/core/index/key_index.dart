import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import '../japanese/normalize.dart';
import '../mdict/mdict_reader.dart';

const int kIndexSchemaVersion = 3;

/// Stable dictionary id from the resolved source path (desktop-compatible:
/// SHA-1 of the absolute path, first 12 hex chars).
String dictIdFor(String mdxPath) {
  String resolved;
  try {
    resolved = File(mdxPath).resolveSymbolicLinksSync();
  } on FileSystemException {
    resolved = File(mdxPath).absolute.path;
  }
  return sha1.convert(utf8.encode(resolved)).toString().substring(0, 12);
}

String keyIndexPath(String indexDir, String mdxPath) =>
    '$indexDir${Platform.pathSeparator}${dictIdFor(mdxPath)}.keys.db';

class KeySpan {
  const KeySpan({
    required this.key,
    required this.index,
    required this.recordStart,
    required this.recordEnd,
  });

  final String key;
  final int index;
  final int recordStart;
  final int recordEnd;
}

class IndexMeta {
  const IndexMeta(this.values);
  final Map<String, String> values;

  String? operator [](String key) => values[key];
}

class KeyIndexProgress {
  const KeyIndexProgress(this.done, this.total);
  final int done;
  final int total;
}

typedef KeyIndexProgressCallback = void Function(KeyIndexProgress progress);
typedef CancelCheck = void Function();

/// Build a per-dictionary SQLite index of headwords and record spans.
///
/// The source MDX is opened read-only and parsed with `readKeys: true`; each
/// key occurrence stores its record start/end so runtime lookups never need
/// the in-memory key list. Stale indexes are replaced atomically.
Future<String> buildKeyIndex({
  required String mdxPath,
  required String dbPath,
  KeyIndexProgressCallback? onProgress,
  CancelCheck? checkCancelled,
  String? readingsFrom,
}) async {
  final file = File(dbPath);
  await file.parent.create(recursive: true);
  final tmp = File('$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp');
  if (await tmp.exists()) await tmp.delete();
  final reader = MdictReader(mdxPath);
  // `keySpans` is all this builder needs; skip the per-key map and the raw
  // key list so a large MDX does not hold three copies of every headword.
  await reader.open(buildKeyMap: false);
  Database? db;
  try {
    db = sqlite3.open(tmp.path);
    db.execute('PRAGMA journal_mode=OFF');
    db.execute('PRAGMA synchronous=OFF');
    db.execute(
      'CREATE TABLE keys(key TEXT, key_norm TEXT, idx INTEGER, '
      'key_rev TEXT, key_norm_rev TEXT, rec_start INTEGER, rec_end INTEGER, '
      'PRIMARY KEY(key, idx))',
    );
    db.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
    final insert = db.prepare(
      'INSERT OR REPLACE INTO keys VALUES (?,?,?,?,?,?,?)',
    );
    final spans = reader.keySpans;
    var done = 0;
    db.execute('BEGIN');
    try {
      for (final span in spans) {
        checkCancelled?.call();
        final key = span.key;
        final norm = normKey(key);
        insert.execute([
          key,
          norm,
          span.index,
          reverseKey(key),
          reverseKey(norm),
          span.recordStart,
          span.recordEnd,
        ]);
        done++;
        if (done % 20000 == 0) {
          db.execute('COMMIT');
          db.execute('BEGIN');
          onProgress?.call(KeyIndexProgress(done, spans.length));
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      insert.close();
    }
    db.execute('CREATE INDEX idx_keys_norm ON keys(key_norm)');
    db.execute('CREATE INDEX idx_keys_rev ON keys(key_rev)');
    db.execute('CREATE INDEX idx_keys_norm_rev ON keys(key_norm_rev)');
    final stat = await File(mdxPath).stat();
    final meta = <String, String>{
      'source_path': File(mdxPath).absolute.path,
      'source_mtime': stat.modified.microsecondsSinceEpoch.toString(),
      'source_size': stat.size.toString(),
      'num_entries': spans.length.toString(),
      'schema_version': kIndexSchemaVersion.toString(),
    };
    final metaInsert = db.prepare('INSERT OR REPLACE INTO meta VALUES (?,?)');
    try {
      for (final entry in meta.entries) {
        metaInsert.execute([entry.key, entry.value]);
      }
    } finally {
      metaInsert.close();
    }
    if (readingsFrom != null) _copyReadings(db, readingsFrom, spans);
    db.close();
    db = null;
    onProgress?.call(KeyIndexProgress(spans.length, spans.length));
    await _replaceFile(tmp, file);
    return dbPath;
  } catch (_) {
    db?.close();
    if (await tmp.exists()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
    rethrow;
  } finally {
    await reader.close();
  }
}

void _copyReadings(Database db, String sourcePath, List<MdictKeySpan> spans) {
  if (!File(sourcePath).existsSync()) return;
  Database? old;
  try {
    old = sqlite3.open(sourcePath, mode: OpenMode.readOnly);
    final has = old.select(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'",
    );
    if (has.isEmpty) return;
    final keys = spans.map((span) => span.key).toSet();
    db.execute(
      'CREATE TABLE IF NOT EXISTS readings(key TEXT PRIMARY KEY, reading_norm TEXT)',
    );
    final insert = db.prepare('INSERT OR REPLACE INTO readings VALUES (?,?)');
    try {
      for (final row in old.select('SELECT key, reading_norm FROM readings')) {
        final key = row['key'] as String? ?? '';
        if (keys.contains(key)) {
          insert.execute([key, row['reading_norm']]);
        }
      }
    } finally {
      insert.close();
    }
    db.execute('CREATE INDEX idx_readings_norm ON readings(reading_norm)');
  } on SqliteException {
    // A broken readings table must not fail the key-index rebuild.
  } finally {
    old?.close();
  }
}

Future<void> _replaceFile(File tmp, File target) async {
  if (Platform.isWindows) {
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
    return;
  }
  try {
    await tmp.rename(target.path);
  } on FileSystemException {
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
  }
}

String reverseKey(String key) =>
    String.fromCharCodes(key.runes.toList(growable: false).reversed);

bool indexIsCurrent(String dbPath, String mdxPath) {
  if (!File(dbPath).existsSync()) return false;
  Database? db;
  try {
    db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    final values = <String, String>{};
    for (final row in db.select('SELECT k, v FROM meta')) {
      values[row['k'] as String] = row['v'] as String;
    }
    final stat = File(mdxPath).statSync();
    return values['source_path'] == File(mdxPath).absolute.path &&
        values['source_mtime'] ==
            stat.modified.microsecondsSinceEpoch.toString() &&
        values['source_size'] == stat.size.toString();
  } on SqliteException {
    return false;
  } on FileSystemException {
    return false;
  } finally {
    db?.close();
  }
}

/// Ensure a current key index exists, building it synchronously when missing.
Future<String> ensureKeyIndex({
  required String mdxPath,
  required String indexDir,
  KeyIndexProgressCallback? onProgress,
  CancelCheck? checkCancelled,
}) async {
  final dbPath = keyIndexPath(indexDir, mdxPath);
  if (indexIsCurrent(dbPath, mdxPath)) return dbPath;
  return buildKeyIndex(
    mdxPath: mdxPath,
    dbPath: dbPath,
    onProgress: onProgress,
    checkCancelled: checkCancelled,
    // A stale index may still hold a valid readings table; copy it forward.
    readingsFrom: File(dbPath).existsSync() ? dbPath : null,
  );
}

/// Read-only query surface over one dictionary's key index.
class KeyIndexReader {
  KeyIndexReader._(this.dbPath, this._db);

  final String dbPath;
  final Database _db;

  static KeyIndexReader open(String dbPath) {
    final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    return KeyIndexReader._(dbPath, db);
  }

  void close() => _db.close();

  Map<String, String> meta() {
    final out = <String, String>{};
    try {
      for (final row in _db.select('SELECT k, v FROM meta')) {
        out[row['k'] as String] = row['v'] as String;
      }
    } on SqliteException {
      // Missing meta is treated as empty.
    }
    return out;
  }

  bool hasReadings() {
    try {
      return _db
          .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'",
          )
          .isNotEmpty;
    } on SqliteException {
      return false;
    }
  }

  List<String> exactKeys(String word, {int limit = 32}) {
    final norm = normKey(word);
    final rows = _db.select(
      'SELECT DISTINCT key FROM keys WHERE key = ? OR key_norm = ? LIMIT ?',
      [word, norm, limit],
    );
    return [for (final row in rows) row['key'] as String];
  }

  List<String> exactKeysMany(List<String> words, {int limit = 400}) {
    final clean = <String>[];
    final seen = <String>{};
    for (final word in words) {
      if (word.isNotEmpty && seen.add(word)) clean.add(word);
    }
    if (clean.isEmpty) return const [];
    final norms = [for (final word in clean) normKey(word)];
    final placeholders = List.filled(clean.length, '?').join(',');
    final rows = _db.select(
      'SELECT DISTINCT key FROM keys WHERE key IN ($placeholders) '
      'OR key_norm IN ($placeholders) LIMIT ?',
      [...clean, ...norms, limit],
    );
    return [for (final row in rows) row['key'] as String];
  }

  List<String> prefixKeys(String prefix, {int limit = 50}) {
    const maxCodepoint = '\u{10FFFF}';
    final norm = normKey(prefix);
    final rows = _db.select(
      'SELECT DISTINCT key FROM keys '
      'WHERE (key >= ? AND key < ?) OR (key_norm >= ? AND key_norm < ?) '
      'ORDER BY key LIMIT ?',
      [prefix, '$prefix$maxCodepoint', norm, '$norm$maxCodepoint', limit],
    );
    return [for (final row in rows) row['key'] as String];
  }

  List<String> suffixKeys(String suffix, {int limit = 50}) {
    const maxCodepoint = '\u{10FFFF}';
    final rev = reverseKey(suffix);
    final normRev = reverseKey(normKey(suffix));
    final rows = _db.select(
      'SELECT DISTINCT key FROM keys '
      'WHERE (key_rev >= ? AND key_rev < ?) '
      'OR (key_norm_rev >= ? AND key_norm_rev < ?) '
      'ORDER BY key LIMIT ?',
      [rev, '$rev$maxCodepoint', normRev, '$normRev$maxCodepoint', limit],
    );
    return [for (final row in rows) row['key'] as String];
  }

  List<KeySpan> spansForKey(String key) {
    final rows = _db.select(
      'SELECT key, idx, rec_start, rec_end FROM keys WHERE key = ? '
      'ORDER BY idx',
      [key],
    );
    return [
      for (final row in rows)
        KeySpan(
          key: row['key'] as String,
          index: (row['idx'] as int?) ?? 0,
          recordStart: (row['rec_start'] as int?) ?? 0,
          recordEnd: (row['rec_end'] as int?) ?? 0,
        ),
    ];
  }

  List<String> readingMatches(String queryNorm, {int limit = 32}) {
    if (!hasReadings()) return const [];
    final rows = _db.select(
      'SELECT key FROM readings WHERE reading_norm = ? LIMIT ?',
      [queryNorm, limit],
    );
    return [for (final row in rows) row['key'] as String];
  }

  List<String> readingPrefixMatches(String queryNorm, {int limit = 8}) {
    if (!hasReadings()) return const [];
    const maxCodepoint = '\u{10FFFF}';
    final rows = _db.select(
      'SELECT key FROM readings WHERE reading_norm >= ? AND reading_norm < ? '
      'ORDER BY reading_norm, key LIMIT ?',
      [queryNorm, '$queryNorm$maxCodepoint', limit],
    );
    return [for (final row in rows) row['key'] as String];
  }

  int countKeys() {
    final rows = _db.select('SELECT COUNT(*) AS n FROM keys');
    return (rows.first['n'] as int?) ?? 0;
  }

  int countDistinctKeys() {
    final rows = _db.select('SELECT COUNT(DISTINCT key) AS n FROM keys');
    return (rows.first['n'] as int?) ?? 0;
  }

  /// Stream key spans grouped by key (`ORDER BY key, idx`) without materializing
  /// a `Set<String>` of every headword. Used by the content-index builder so a
  /// multi-hundred-thousand-entry dictionary stays within Android's heap.
  void forEachSpanOrdered(
    void Function(String key, int recordStart, int recordEnd) onSpan,
  ) {
    final statement = _db.prepare(
      'SELECT key, rec_start, rec_end FROM keys ORDER BY key, idx',
    );
    try {
      final cursor = statement.selectCursor();
      while (cursor.moveNext()) {
        final row = cursor.current;
        onSpan(
          row['key'] as String? ?? '',
          (row['rec_start'] as int?) ?? 0,
          (row['rec_end'] as int?) ?? 0,
        );
      }
    } finally {
      statement.close();
    }
  }
}
