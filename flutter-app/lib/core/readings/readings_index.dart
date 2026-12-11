import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../index/key_index.dart';
import '../japanese/normalize.dart';
import '../unidic/kanji.dart';
import '../unidic/tokenizer.dart';

class ReadingsBuildResult {
  const ReadingsBuildResult({
    required this.added,
    required this.totalReadings,
    required this.scannedKeys,
  });

  final int added;
  final int totalReadings;
  final int scannedKeys;
}

/// Add/refresh the kanji-headword -> kana reading table inside one key-index
/// DB. Existing rows are skipped (incremental); the shared cache avoids
/// re-tokenizing common words across dictionaries.
Future<ReadingsBuildResult> buildReadingsIndex({
  required String mdxPath,
  required String indexDir,
  required Tokenizer tokenizer,
  String? cacheDbPath,
  void Function(int done, int total)? onProgress,
  void Function()? checkCancelled,
}) async {
  final dbPath = await ensureKeyIndex(mdxPath: mdxPath, indexDir: indexDir);
  // Write into a copy and swap it in. The previous implementation wrote the
  // readings table into the key index in place while lookups could be reading
  // that same SQLite file, which is not safe with journal_mode=OFF and showed
  // up as query failures/crashes during a readings build.
  final target = File(dbPath);
  final tmp = File('$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp');
  if (await tmp.exists()) await tmp.delete();
  await target.copy(tmp.path);
  Database? db;
  Database? cache;
  try {
    db = sqlite3.open(tmp.path);
    db.execute('PRAGMA journal_mode=OFF');
    db.execute('PRAGMA synchronous=OFF');
    db.execute(
      'CREATE TABLE IF NOT EXISTS readings(key TEXT PRIMARY KEY, reading_norm TEXT)',
    );
    final done = <String>{
      for (final row in db.select('SELECT key FROM readings'))
        row['key'] as String,
    };
    if (cacheDbPath != null) {
      final cacheFile = File(cacheDbPath);
      await cacheFile.parent.create(recursive: true);
      cache = sqlite3.open(cacheDbPath);
      cache.execute('PRAGMA journal_mode=OFF');
      cache.execute('PRAGMA synchronous=OFF');
      cache.execute(
        'CREATE TABLE IF NOT EXISTS readings_cache('
        'word TEXT PRIMARY KEY, reading TEXT)',
      );
      cache.execute('BEGIN');
    }
    final totalKeys =
        (db.select('SELECT COUNT(DISTINCT key) AS n FROM keys').first['n']
            as int?) ??
        0;
    final keyStatement = db.prepare('SELECT DISTINCT key FROM keys');
    final keyCursor = keyStatement.selectCursor();
    final insert = db.prepare('INSERT OR REPLACE INTO readings VALUES (?,?)');
    final cacheGet = cache?.prepare(
      'SELECT reading FROM readings_cache WHERE word = ?',
    );
    final cachePut = cache?.prepare(
      'INSERT OR REPLACE INTO readings_cache VALUES (?,?)',
    );
    var added = 0;
    var scanned = 0;
    db.execute('BEGIN');
    try {
      // One write transaction and one read cursor. Committing mid-cursor on
      // the same connection can fail with "SQL statements in progress"; with
      // journal_mode=OFF the transaction is not holding a rollback journal.
      while (keyCursor.moveNext()) {
        final row = keyCursor.current;
        checkCancelled?.call();
        scanned++;
        final key = row['key'] as String? ?? '';
        if (key.isEmpty || done.contains(key) || !hasKanji(key)) {
          if (scanned % 500 == 0) onProgress?.call(scanned, totalKeys);
          continue;
        }
        String? reading;
        if (cacheGet != null) {
          final rows = cacheGet.select([key]);
          if (rows.isNotEmpty) reading = rows.first['reading'] as String?;
        }
        reading ??= tokenizer.readingFor(key);
        if (reading == null || reading.isEmpty) {
          if (scanned % 500 == 0) onProgress?.call(scanned, totalKeys);
          continue;
        }
        insert.execute([key, normKey(reading)]);
        if (cachePut != null) cachePut.execute([key, reading]);
        done.add(key);
        added++;
        if (onProgress != null && scanned % 500 == 0) {
          onProgress(scanned, totalKeys);
        }
      }
    } finally {
      keyStatement.close();
    }
    try {
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      try {
        cache?.execute('ROLLBACK');
      } catch (_) {}
      rethrow;
    } finally {
      insert.close();
      cacheGet?.close();
      cachePut?.close();
    }
    try {
      cache?.execute('COMMIT');
    } catch (_) {
      // The cache is an optimization; a failed commit only loses a few rows.
    }
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_readings_norm ON readings(reading_norm)',
    );
    final total =
        db.select('SELECT COUNT(*) AS n FROM readings').first['n'] as int;
    onProgress?.call(totalKeys, totalKeys);
    db.close();
    db = null;
    cache?.close();
    cache = null;
    await _replaceFile(tmp, target);
    return ReadingsBuildResult(
      added: added,
      totalReadings: total,
      scannedKeys: scanned,
    );
  } catch (_) {
    db?.close();
    cache?.close();
    if (await tmp.exists()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
    rethrow;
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
