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
  final db = sqlite3.open(dbPath);
  Database? cache;
  try {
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
    final keys = <String>[
      for (final row in db.select('SELECT DISTINCT key FROM keys'))
        row['key'] as String,
    ];
    final insert = db.prepare(
      'INSERT OR REPLACE INTO readings VALUES (?,?)',
    );
    final cacheGet = cache?.prepare(
      'SELECT reading FROM readings_cache WHERE word = ?',
    );
    final cachePut = cache?.prepare(
      'INSERT OR REPLACE INTO readings_cache VALUES (?,?)',
    );
    var added = 0;
    var scanned = 0;
    var batch = 0;
    db.execute('BEGIN');
    try {
      for (final key in keys) {
        checkCancelled?.call();
        scanned++;
        if (done.contains(key) || !hasKanji(key)) continue;
        String? reading;
        if (cacheGet != null) {
          final rows = cacheGet.select([key]);
          if (rows.isNotEmpty) reading = rows.first['reading'] as String?;
        }
        reading ??= tokenizer.readingFor(key);
        if (reading == null || reading.isEmpty) continue;
        insert.execute([key, normKey(reading)]);
        if (cachePut != null) cachePut.execute([key, reading]);
        done.add(key);
        added++;
        batch++;
        if (batch >= 2000) {
          db.execute('COMMIT');
          db.execute('BEGIN');
          batch = 0;
        }
        if (onProgress != null && scanned % 500 == 0) {
          onProgress(scanned, keys.length);
        }
      }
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
    db.execute('CREATE INDEX IF NOT EXISTS idx_readings_norm ON readings(reading_norm)');
    final total = db.select('SELECT COUNT(*) AS n FROM readings').first['n'] as int;
    onProgress?.call(keys.length, keys.length);
    return ReadingsBuildResult(
      added: added,
      totalReadings: total,
      scannedKeys: scanned,
    );
  } finally {
    cache?.close();
    db.close();
  }
}
