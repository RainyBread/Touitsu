import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../japanese/normalize.dart';
import '../models/dictionary.dart';
import 'key_index.dart';

/// Shared frequency DB: per-word dictionary coverage plus an optional
/// user-imported corpus (preserved across coverage rebuilds).
String coverageDbPath(String dataDir) =>
    '$dataDir${Platform.pathSeparator}frequency.db';

class CoverageBuildResult {
  const CoverageBuildResult({
    required this.dictsUsed,
    required this.words,
    required this.path,
    this.corpusWords = 0,
  });

  final int dictsUsed;
  final int words;
  final String path;
  final int corpusWords;
}

/// Rebuild the coverage table from enabled+available dictionaries.
///
/// Each normalized key counts once per dictionary. Existing `corpus` rows (and
/// `corpus_*` meta values) are copied into the new DB before it atomically
/// replaces the old one.
Future<CoverageBuildResult> rebuildCoverage({
  required String dataDir,
  required List<Dictionary> dictionaries,
  required String indexDir,
  void Function(int done, int total)? onProgress,
  void Function()? checkCancelled,
}) async {
  final candidates = [
    for (final dictionary in dictionaries)
      if (dictionary.enabled &&
          dictionary.available &&
          dictionary.mdxPath.isNotEmpty)
        dictionary,
  ];
  var dictsUsed = 0;
  var words = 0;
  final total = candidates.length;
  var done = 0;

  final dbPath = coverageDbPath(dataDir);
  final target = File(dbPath);
  await target.parent.create(recursive: true);
  final preserved = _readPreservedCorpus(dbPath);
  final tmp = File('$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp');
  if (await tmp.exists()) await tmp.delete();

  Database? db;
  var inTx = false;
  try {
    db = sqlite3.open(tmp.path);
    db.execute('PRAGMA journal_mode=OFF');
    db.execute('PRAGMA synchronous=OFF');
    _ensureTables(db);
    db.execute('BEGIN');
    inTx = true;

    // Aggregate straight into SQLite. The old implementation accumulated a
    // Dart Map of every normalized headword first, which could be hundreds of
    // megabytes when several large dictionaries were enabled.
    final freqInsert = db.prepare(
      'INSERT INTO freq(word_norm, dict_count) VALUES (?, 1) '
      'ON CONFLICT(word_norm) DO UPDATE SET dict_count = dict_count + 1',
    );
    try {
      for (final dictionary in candidates) {
        checkCancelled?.call();
        String keyDbPath;
        try {
          keyDbPath = await ensureKeyIndex(
            mdxPath: dictionary.mdxPath,
            indexDir: indexDir,
          );
        } on Exception {
          // One broken dictionary must not abort the whole rebuild.
          done++;
          onProgress?.call(done, total);
          continue;
        }
        Database? keyDb;
        try {
          keyDb = sqlite3.open(keyDbPath, mode: OpenMode.readOnly);
          final statement = keyDb.prepare('SELECT DISTINCT key_norm FROM keys');
          try {
            final cursor = statement.selectCursor();
            var scanned = 0;
            while (cursor.moveNext()) {
              scanned++;
              if (scanned % 2000 == 0) checkCancelled?.call();
              final keyNorm = cursor.current['key_norm'] as String? ?? '';
              if (keyNorm.isEmpty) continue;
              freqInsert.execute([keyNorm]);
            }
          } finally {
            statement.close();
          }
          dictsUsed++;
        } on SqliteException {
          // An unreadable key index is skipped like a broken dictionary.
        } finally {
          keyDb?.close();
        }
        done++;
        onProgress?.call(done, total);
      }
    } finally {
      freqInsert.close();
    }

    if (preserved.rows.isNotEmpty) {
      final corpusInsert = db.prepare(
        'INSERT OR REPLACE INTO corpus(word_norm, count, rank, source) '
        'VALUES (?, ?, ?, ?)',
      );
      try {
        for (final row in preserved.rows) {
          corpusInsert.execute(row);
        }
      } finally {
        corpusInsert.close();
      }
    }

    words =
        (db.select('SELECT COUNT(*) AS n FROM freq').first['n'] as int?) ?? 0;
    final meta = <String, String>{
      'built_at': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
      'total_dicts': '$dictsUsed',
      'words': '$words',
    };
    meta.addAll(preserved.meta);
    final metaInsert = db.prepare('INSERT OR REPLACE INTO meta VALUES (?, ?)');
    try {
      for (final entry in meta.entries) {
        metaInsert.execute([entry.key, entry.value]);
      }
    } finally {
      metaInsert.close();
    }

    db.execute('COMMIT');
    inTx = false;
    db.close();
    db = null;
  } catch (_) {
    if (inTx) {
      try {
        db?.execute('ROLLBACK');
      } catch (_) {
        // The transaction may already be gone; the temp DB is discarded.
      }
      inTx = false;
    }
    db?.close();
    db = null;
    await _deleteQuietly(tmp);
    rethrow;
  } finally {
    db?.close();
  }

  try {
    await _replaceFile(tmp, target);
  } catch (_) {
    await _deleteQuietly(tmp);
    rethrow;
  }
  return CoverageBuildResult(
    dictsUsed: dictsUsed,
    words: words,
    path: dbPath,
    corpusWords: preserved.rows.length,
  );
}

/// Normalized headword -> number of enabled dictionaries containing it.
/// Words missing from the DB (or a missing DB) are simply absent.
Map<String, int> coverageFor({
  required String dataDir,
  required Iterable<String> words,
}) {
  final normalized = <String>[];
  final seen = <String>{};
  for (final word in words) {
    final norm = normKey(word);
    if (norm.isNotEmpty && seen.add(norm)) normalized.add(norm);
  }
  if (normalized.isEmpty) return {};
  final path = coverageDbPath(dataDir);
  if (!File(path).existsSync()) return {};

  final out = <String, int>{};
  Database? db;
  try {
    db = sqlite3.open(path, mode: OpenMode.readOnly);
    const chunkSize = 400;
    for (var offset = 0; offset < normalized.length; offset += chunkSize) {
      final end = offset + chunkSize > normalized.length
          ? normalized.length
          : offset + chunkSize;
      final chunk = normalized.sublist(offset, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      for (final row in db.select(
        'SELECT word_norm, dict_count FROM freq '
        'WHERE word_norm IN ($placeholders)',
        chunk,
      )) {
        final wordNorm = row['word_norm'] as String? ?? '';
        if (wordNorm.isEmpty) continue;
        out[wordNorm] = (row['dict_count'] as int?) ?? 0;
      }
    }
  } on SqliteException {
    // Missing/corrupt table: absent values mean zero coverage.
  } finally {
    db?.close();
  }
  return out;
}

void _ensureTables(Database db) {
  db.execute(
    'CREATE TABLE IF NOT EXISTS freq('
    'word_norm TEXT PRIMARY KEY, dict_count INTEGER)',
  );
  db.execute(
    'CREATE TABLE IF NOT EXISTS corpus('
    'word_norm TEXT PRIMARY KEY, count INTEGER, rank INTEGER, source TEXT)',
  );
  db.execute('CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT)');
}

({List<List<Object?>> rows, Map<String, String> meta}) _readPreservedCorpus(
  String dbPath,
) {
  final rows = <List<Object?>>[];
  final meta = <String, String>{};
  if (!File(dbPath).existsSync()) return (rows: rows, meta: meta);
  Database? db;
  try {
    db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    final hasCorpus = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='corpus'",
        )
        .isNotEmpty;
    if (hasCorpus) {
      for (final row in db.select(
        'SELECT word_norm, count, rank, source FROM corpus',
      )) {
        rows.add([row['word_norm'], row['count'], row['rank'], row['source']]);
      }
    }
    try {
      for (final row in db.select('SELECT k, v FROM meta')) {
        final key = row['k'] as String? ?? '';
        if (key.startsWith('corpus_')) {
          meta[key] = row['v'] as String? ?? '';
        }
      }
    } on SqliteException {
      // No meta table: nothing to preserve.
    }
  } on SqliteException {
    // A corrupt old DB must not block a fresh rebuild.
  } finally {
    db?.close();
  }
  return (rows: rows, meta: meta);
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {
    // Best effort: the temp file may already be gone or be locked.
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
