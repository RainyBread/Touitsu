import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../mdict/mdict_reader.dart';
import '../text/html_text.dart';
import 'key_index.dart';

/// Schema version stored in the content index `meta` table.
const int kContentSchemaVersion = 1;

const String _ftsTable = 'entries_fts';

/// Raised when a content search targets a dictionary without a current index.
class ContentIndexMissing implements Exception {
  ContentIndexMissing(this.mdxPath);

  final String mdxPath;

  @override
  String toString() => 'ContentIndexMissing: $mdxPath';
}

/// Per-dictionary definition-body index, mirroring the desktop layout.
String contentIndexPath(String indexDir, String mdxPath) =>
    '$indexDir${Platform.pathSeparator}${dictIdFor(mdxPath)}.content.db';

class ContentHit {
  const ContentHit({required this.key, required this.snippet});

  final String key;
  final String snippet;
}

class ContentSearchResult {
  const ContentSearchResult({
    required this.query,
    required this.shortQuery,
    required this.items,
    required this.totalIndexed,
  });

  final String query;

  /// True when the query was too short for the trigram tokenizer and the
  /// bounded LIKE fallback was used.
  final bool shortQuery;
  final List<ContentHit> items;
  final int totalIndexed;
}

class ContentIndexStatus {
  const ContentIndexStatus({
    required this.indexed,
    required this.current,
    required this.stale,
    required this.entries,
    required this.path,
    this.builtAt,
    this.error,
  });

  final bool indexed;
  final bool current;
  final bool stale;
  final int entries;
  final String path;
  final String? builtAt;
  final String? error;
}

class ContentIndexBuildResult {
  const ContentIndexBuildResult({
    required this.mdxPath,
    required this.path,
    required this.entries,
    required this.skipped,
    this.skippedErrors = 0,
    this.skippedRedirects = 0,
    this.totalKeys = 0,
  });

  final String mdxPath;
  final String path;

  /// Number of searchable (non-empty) bodies written.
  final int entries;

  /// True when a current index already existed and [force] was false.
  final bool skipped;
  final int skippedErrors;
  final int skippedRedirects;
  final int totalKeys;
}

/// Build or refresh one dictionary's FTS5 content index.
///
/// Every distinct key is read through the key-index spans, HTML is stripped to
/// plain text, and the result is written to a temp DB that atomically replaces
/// the previous index. Cancelling (via [checkCancelled] throwing) rolls back
/// and deletes the temp DB, leaving the previous index untouched.
Future<ContentIndexBuildResult> buildContentIndex({
  required String mdxPath,
  required String indexDir,
  void Function(int done, int total)? onProgress,
  void Function()? checkCancelled,
  bool force = false,
}) async {
  final dbPath = contentIndexPath(indexDir, mdxPath);
  if (!force) {
    final existing = contentStatus(mdxPath: mdxPath, indexDir: indexDir);
    if (existing.current) {
      return ContentIndexBuildResult(
        mdxPath: mdxPath,
        path: dbPath,
        entries: existing.entries,
        skipped: true,
      );
    }
  }

  final keyDbPath = await ensureKeyIndex(mdxPath: mdxPath, indexDir: indexDir);
  final target = File(dbPath);
  await target.parent.create(recursive: true);
  final tmp = File('$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp');
  if (await tmp.exists()) await tmp.delete();

  final keyReader = KeyIndexReader.open(keyDbPath);
  final reader = MdictReader(mdxPath);
  Database? db;
  PreparedStatement? insert;
  var inTx = false;
  var entries = 0;
  var skippedErrors = 0;
  var skippedRedirects = 0;
  var totalKeys = 0;
  try {
    // The content builder only needs record offsets, which are already in the
    // key index. Opening the MDX with `readKeys: true` here made it retain the
    // complete key list and key map again (in a second isolate if started from
    // the UI), a major source of Android memory pressure.
    await reader.open(readKeys: false);
    totalKeys = keyReader.countDistinctKeys();

    db = sqlite3.open(tmp.path);
    db.execute('PRAGMA journal_mode=OFF');
    db.execute('PRAGMA synchronous=OFF');
    db.execute(
      "CREATE VIRTUAL TABLE $_ftsTable USING fts5("
      "key UNINDEXED, body, tokenize='trigram')",
    );
    db.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
    final insertStmt = db.prepare(
      'INSERT INTO $_ftsTable(key, body) VALUES (?, ?)',
    );
    insert = insertStmt;
    db.execute('BEGIN');
    inTx = true;

    final batch = <(String, String)>[];
    var done = 0;
    void flush() {
      if (batch.isEmpty) return;
      for (final item in batch) {
        insertStmt.execute([item.$1, item.$2]);
      }
      batch.clear();
    }

    var currentKey = '';
    var haveKey = false;
    final payloads = <String>[];
    void flushKey() {
      if (!haveKey) return;
      if (payloads.isNotEmpty &&
          payloads.first.trimLeft().startsWith('@@@LINK=')) {
        // Redirects have no searchable definition of their own.
        skippedRedirects++;
      } else {
        final body = htmlToText(payloads.join('<hr>'));
        if (body.isNotEmpty) batch.add((currentKey, body));
      }
      if (batch.length >= 1000) {
        flush();
        db!.execute('COMMIT');
        db.execute('BEGIN');
      }
      done++;
      if (done % 500 == 0 || done == totalKeys) {
        onProgress?.call(done, totalKeys);
      }
      haveKey = false;
      payloads.clear();
    }

    keyReader.forEachSpanOrdered((key, recordStart, recordEnd) {
      checkCancelled?.call();
      if (!haveKey || key != currentKey) {
        flushKey();
        currentKey = key;
        haveKey = true;
      }
      try {
        payloads.add(
          reader.header.encoding
              .decode(reader.readRecord(recordStart, recordEnd))
              .replaceAll('\x00', ''),
        );
      } catch (_) {
        // One unreadable entry must not abort the whole index build.
        skippedErrors++;
      }
    });
    flushKey();

    entries =
        (db.select('SELECT COUNT(*) AS n FROM $_ftsTable').first['n']
            as int?) ??
        0;
    final stat = await File(mdxPath).stat();
    final meta = <String, String>{
      'source_path': File(mdxPath).absolute.path,
      'source_mtime': stat.modified.microsecondsSinceEpoch.toString(),
      'source_size': stat.size.toString(),
      'schema_version': '$kContentSchemaVersion',
      'built_at': DateTime.now().toIso8601String(),
      'num_entries': '$entries',
    };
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
  } catch (_) {
    if (inTx) {
      try {
        db?.execute('ROLLBACK');
      } catch (_) {
        // The transaction may already be gone; the temp DB is discarded.
      }
      inTx = false;
    }
    insert?.close();
    insert = null;
    db?.close();
    db = null;
    await _deleteQuietly(tmp);
    rethrow;
  } finally {
    insert?.close();
    db?.close();
    keyReader.close();
    await reader.close();
  }

  try {
    await _replaceFile(tmp, target);
  } catch (_) {
    await _deleteQuietly(tmp);
    rethrow;
  }
  return ContentIndexBuildResult(
    mdxPath: mdxPath,
    path: dbPath,
    entries: entries,
    skipped: false,
    skippedErrors: skippedErrors,
    skippedRedirects: skippedRedirects,
    totalKeys: totalKeys,
  );
}

/// Report whether a current content index exists, without building it.
ContentIndexStatus contentStatus({
  required String mdxPath,
  required String indexDir,
}) {
  final path = contentIndexPath(indexDir, mdxPath);
  final file = File(path);
  if (!file.existsSync()) {
    return ContentIndexStatus(
      indexed: false,
      current: false,
      stale: false,
      entries: 0,
      path: path,
    );
  }
  Database? db;
  try {
    db = sqlite3.open(path, mode: OpenMode.readOnly);
    final hasFts = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='$_ftsTable'",
        )
        .isNotEmpty;
    var entries = 0;
    if (hasFts) {
      entries =
          (db.select('SELECT COUNT(*) AS n FROM $_ftsTable').first['n']
              as int?) ??
          0;
    }
    final meta = <String, String>{};
    try {
      for (final row in db.select('SELECT k, v FROM meta')) {
        final key = row['k'] as String?;
        final value = row['v'] as String?;
        if (key != null && value != null) meta[key] = value;
      }
    } on SqliteException {
      // Missing/unreadable meta means the index cannot be current.
    }
    final current = hasFts && _metaMatchesSource(meta, mdxPath);
    return ContentIndexStatus(
      indexed: true,
      current: current,
      stale: !current,
      entries: entries,
      path: path,
      builtAt: meta['built_at'],
    );
  } on SqliteException catch (error) {
    return ContentIndexStatus(
      indexed: true,
      current: false,
      stale: true,
      entries: 0,
      path: path,
      error: error.toString(),
    );
  } on FileSystemException catch (error) {
    return ContentIndexStatus(
      indexed: true,
      current: false,
      stale: true,
      entries: 0,
      path: path,
      error: error.toString(),
    );
  } finally {
    db?.close();
  }
}

/// Search definition bodies, throwing [ContentIndexMissing] when the index is
/// absent or stale.
Future<ContentSearchResult> searchContentIndex({
  required String mdxPath,
  required String indexDir,
  required String query,
  int limit = 5,
}) async {
  final status = contentStatus(mdxPath: mdxPath, indexDir: indexDir);
  if (!status.current) throw ContentIndexMissing(mdxPath);
  final q = query.trim();
  final capped = limit < 1 ? 1 : (limit > 20 ? 20 : limit);
  final db = sqlite3.open(status.path, mode: OpenMode.readOnly);
  try {
    if (q.isEmpty) {
      return ContentSearchResult(
        query: q,
        shortQuery: true,
        items: const [],
        totalIndexed: 0,
      );
    }
    final List<ContentHit> items;
    if (q.length >= 3) {
      final rows = db.select(
        "SELECT key, snippet($_ftsTable, 1, '<mark>', '</mark>', '…', 32) "
        'FROM $_ftsTable WHERE $_ftsTable MATCH ? '
        'ORDER BY bm25($_ftsTable) LIMIT ?',
        [_ftsPhrase(q), capped],
      );
      items = [
        for (final row in rows)
          ContentHit(
            key: row.columnAt(0) as String? ?? '',
            snippet: _escapeSnippet(row.columnAt(1) as String? ?? ''),
          ),
      ];
    } else {
      // The trigram tokenizer cannot match 1-2 characters; keep short common
      // Japanese queries working via a bounded LIKE scan.
      final like = '%${_escapeLike(q)}%';
      final rows = db.select(
        "SELECT key, body FROM $_ftsTable "
        "WHERE body LIKE ? ESCAPE '\\' LIMIT ?",
        [like, capped],
      );
      items = [
        for (final row in rows)
          ContentHit(
            key: row.columnAt(0) as String? ?? '',
            snippet: _markLikeSnippet(row.columnAt(1) as String? ?? '', q),
          ),
      ];
    }
    final total =
        (db.select('SELECT COUNT(*) AS n FROM $_ftsTable').first['n']
            as int?) ??
        0;
    return ContentSearchResult(
      query: q,
      shortQuery: q.length < 3,
      items: items,
      totalIndexed: total,
    );
  } finally {
    db.close();
  }
}

bool _metaMatchesSource(Map<String, String> meta, String mdxPath) {
  FileStat stat;
  try {
    stat = File(mdxPath).statSync();
  } on FileSystemException {
    return false;
  }
  return meta['source_path'] == File(mdxPath).absolute.path &&
      meta['source_mtime'] == stat.modified.microsecondsSinceEpoch.toString() &&
      meta['source_size'] == stat.size.toString() &&
      meta['schema_version'] == '$kContentSchemaVersion';
}

String _ftsPhrase(String query) => '"${query.replaceAll('"', '""')}"';

String _escapeLike(String query) =>
    query.replaceAllMapped(RegExp(r'[\\%_]'), (match) => '\\${match[0]}');

String _escapeSnippet(String snippet) {
  // Escape markup without escaping '/', otherwise the closing </mark> marker
  // becomes `&lt;&#47;mark&gt;` and can no longer be restored as a tag.
  final escaped = snippet
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return escaped
      .replaceAll('&lt;mark&gt;', '<mark>')
      .replaceAll('&lt;/mark&gt;', '</mark>');
}

/// Plain-text snippet around a literal hit, HTML-escaped except for the
/// injected `<mark>` tags.
String _markLikeSnippet(String body, String query, {int radius = 48}) {
  if (body.isEmpty) return '';
  final index = query.isEmpty
      ? -1
      : body.toLowerCase().indexOf(query.toLowerCase());
  const escaper = HtmlEscape();
  if (index < 0) {
    final end = body.length > radius * 2 ? radius * 2 : body.length;
    final text = body.substring(0, end).trim();
    final suffix = end < body.length ? '…' : '';
    return '${escaper.convert(text)}$suffix';
  }
  final start = index - radius < 0 ? 0 : index - radius;
  final end = index + query.length + radius > body.length
      ? body.length
      : index + query.length + radius;
  final prefix = start > 0 ? '…' : '';
  final suffix = end < body.length ? '…' : '';
  final before = escaper.convert(body.substring(start, index));
  final hit = escaper.convert(body.substring(index, index + query.length));
  final after = escaper.convert(body.substring(index + query.length, end));
  return '$prefix$before<mark>$hit</mark>$after$suffix';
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
