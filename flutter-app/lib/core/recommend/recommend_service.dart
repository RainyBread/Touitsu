import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import '../index/coverage_index.dart';
import '../index/key_index.dart';
import '../japanese/deinflect.dart';
import '../japanese/normalize.dart';
import '../mdict/mdict_reader.dart';
import '../models/dictionary.dart';

/// POS gate for seeds and cards.
///
/// The desktop implementation runs UniDic/MeCab. The port takes a callback so
/// the app can pass a `MecabWorker`/`MecabTokenizer`-backed filter built in its
/// isolate without this library depending on `package:mecab`. The default
/// allows every word, matching the desktop behaviour when UniDic is missing.
typedef WordFilter = bool Function(String word);

bool _allowEveryWord(String word) => true;

class RecommendBuildResult {
  const RecommendBuildResult({
    required this.seeds,
    required this.relations,
    required this.path,
  });

  final int seeds;
  final int relations;
  final String path;
}

class RecommendBuildProgress {
  const RecommendBuildProgress({
    required this.phase,
    required this.done,
    required this.total,
  });

  final String phase;
  final int done;
  final int total;
}

// ---------------------------------------------------------------------------
// Constants mirrored from src/touitsu/core/recommend.py.
// ---------------------------------------------------------------------------

const int kSamplePerSource = 36;
const int kMaxSeeds = 240;
const int kMinRelations = 6;
const int kMaxRelations = 28;
const int kMaxFanout = 220;
const int kMaxReferences = 4;
const int kMaxFamiliar = 12;

/// Seed source balance order. A dictionary's "source type" is its first tag
/// in this order; tags outside it never enter the balanced seed pool.
const List<String> _sourceTypes = <String>[
  'dual',
  'ja_zh',
  'ja_ja',
  'thesaurus',
  'etymology',
];

/// Kana, CJK ideographs and the iteration/abbreviation marks used to decide
/// whether a candidate word is real enough to store. Explicit escapes mirror
/// Python's character class exactly: U+3040–U+30FF, U+3400–U+4DBF,
/// U+4E00–U+9FFF, U+F900–U+FAFF, plus 々〆ヵヶ. The U+F900–U+FAFF range is
/// compatibility ideographs that look like ordinary kanji but are distinct
/// code points.
final RegExp _kanaKanji = RegExp(
  '[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF'
  '\u3005\u3006\u30F5\u30F6]',
);

/// Exactly Python's `_ENTRY_HREF_RE`; the target group is lazy and may not
/// span a newline (Python's `.` does not match newlines without DOTALL).
final RegExp _entryHref = RegExp(
  r'''href=(["'])entry://(.*?)\1''',
  caseSensitive: false,
);

final RegExp _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _badWordChars = RegExp(r'''[\s/#'"<>]''');
final RegExp _asciiDigits = RegExp(r'^[0-9]+$');
final RegExp _liveHeadingDigits = RegExp(r'[0-9_]');

// ---------------------------------------------------------------------------
// Small helpers shared by the build and selection paths.
// ---------------------------------------------------------------------------

String _joinPath(String dir, String name) {
  if (dir.isEmpty) return name;
  final trimmed = dir.replaceFirst(RegExp(r'[\\/]+$'), '');
  return '$trimmed${Platform.pathSeparator}$name';
}

String _tmpPathFor(String path) {
  final slash = math.max(path.lastIndexOf('/'), path.lastIndexOf(r'\'));
  final dot = path.lastIndexOf('.');
  if (dot > slash) return '${path.substring(0, dot)}.tmp';
  return '$path.tmp';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _isoSeconds(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${_twoDigits(time.month)}-${_twoDigits(time.day)}'
    'T${_twoDigits(time.hour)}:${_twoDigits(time.minute)}:'
    '${_twoDigits(time.second)}';

String _todayIso() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${_twoDigits(now.month)}-${_twoDigits(now.day)}';
}

/// Python's `_digest`: SHA-1 over `str(part)` + NUL for each part.
String _digest(List<Object?> parts) {
  final bytes = <int>[];
  for (final part in parts) {
    bytes.addAll(utf8.encode('${part ?? 'None'}'));
    bytes.add(0);
  }
  return sha1.convert(bytes).toString();
}

String _rank(String day, int rotation, List<Object?> parts) =>
    _digest(<Object?>[day, rotation, ...parts]);

/// Rounds like Python's `round(value, digits)` for the non-negative values
/// used by relation weights.
double _roundTo(double value, int digits) {
  final scale = math.pow(10, digits).toDouble();
  return (value * scale).round() / scale;
}

bool _hasBmpKanji(String text) {
  for (final rune in text.runes) {
    if (rune >= 0x3400 && rune <= 0x9FFF) return true;
  }
  return false;
}

bool _isAllAsciiDigits(String word) => _asciiDigits.hasMatch(word);

/// `urllib.parse.unquote` for UTF-8: percent escapes are collected as bytes,
/// literal text is encoded as UTF-8, and invalid bytes become U+FFFD.
String _unquote(String text) {
  if (!text.contains('%')) return text;
  final bytes = <int>[];
  var start = 0;
  var index = 0;
  while (index < text.length) {
    final code = text.codeUnitAt(index);
    if (code == 0x25 && index + 2 < text.length) {
      final high = _hexValue(text.codeUnitAt(index + 1));
      final low = _hexValue(text.codeUnitAt(index + 2));
      if (high >= 0 && low >= 0) {
        if (start < index) {
          bytes.addAll(utf8.encode(text.substring(start, index)));
        }
        bytes.add(high * 16 + low);
        index += 3;
        start = index;
        continue;
      }
    }
    index++;
  }
  if (start < text.length) bytes.addAll(utf8.encode(text.substring(start)));
  return utf8.decode(bytes, allowMalformed: true);
}

int _hexValue(int code) {
  if (code >= 0x30 && code <= 0x39) return code - 0x30;
  if (code >= 0x41 && code <= 0x46) return code - 0x41 + 10;
  if (code >= 0x61 && code <= 0x66) return code - 0x61 + 10;
  return -1;
}

String? _stringOrNull(Object? value) {
  if (value == null) return null;
  return value is String ? value : value.toString();
}

int? _intOrNull(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double _doubleValue(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}

/// A dictionary's seed source type: its first tag in [_sourceTypes].
String? _sourceTypeOf(Dictionary dictionary) {
  final tags = dictionary.tags.toSet();
  for (final type in _sourceTypes) {
    if (tags.contains(type)) return type;
  }
  return null;
}

/// Python's `_dict_tag`: thesaurus wins, then the first catalog tag.
String _dictTag(Dictionary dictionary) {
  final tags = dictionary.tags;
  if (tags.contains('thesaurus')) return 'thesaurus';
  return tags.isNotEmpty ? tags.first : 'other';
}

String _dictGroup(Dictionary dictionary) =>
    dictionary.groups.isNotEmpty ? dictionary.groups.first : '';

/// Enabled, present dictionaries. Mirrors `_enabled_dicts` plus the catalogue's
/// `available` flag (which the Dart model computes from the MDX path).
List<Dictionary> _enabledDictionaries(List<Dictionary> dictionaries) {
  return <Dictionary>[
    for (final dictionary in dictionaries)
      if (dictionary.enabled &&
          dictionary.available &&
          dictionary.mdxPath.isNotEmpty)
        dictionary,
  ];
}

/// Up to four reference dictionaries for compounds and export keys.
List<Dictionary> _pickReferenceDicts(List<Dictionary> dictionaries) {
  int groupOf(Dictionary dictionary) {
    final tags = dictionary.tags.toSet();
    if (tags.contains('dual') || tags.contains('ja_zh')) return 0;
    if (tags.contains('ja_ja')) return 1;
    if (tags.contains('etymology')) return 2;
    return 3;
  }

  final sorted = <Dictionary>[...dictionaries];
  sorted.sort((a, b) {
    final group = groupOf(a).compareTo(groupOf(b));
    if (group != 0) return group;
    final priority = a.priority.compareTo(b.priority);
    if (priority != 0) return priority;
    return a.name.compareTo(b.name);
  });
  return sorted.take(kMaxReferences).toList();
}

/// Balanced seed sources across dictionary types (two per type max).
List<Dictionary> _pickSeedSources(List<Dictionary> dictionaries) {
  final groups = <String, List<Dictionary>>{};
  for (final dictionary in dictionaries) {
    final type = _sourceTypeOf(dictionary);
    if (type == null) continue;
    (groups[type] ??= <Dictionary>[]).add(dictionary);
  }
  final out = <Dictionary>[];
  for (final type in _sourceTypes) {
    final group = groups[type];
    if (group == null) continue;
    group.sort((a, b) {
      final priority = a.priority.compareTo(b.priority);
      if (priority != 0) return priority;
      return a.name.compareTo(b.name);
    });
    out.addAll(group.take(2));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Index handles: one key index + one lazily opened MDX reader per dictionary.
// ---------------------------------------------------------------------------

/// Per-dictionary read-only access used by the pool build and live explore.
///
/// [KeyIndexReader] supplies the public query surface (exact keys, spans,
/// prefix/suffix ranges). A second raw read-only [Database] handle is kept for
/// the three queries Python needs that KeyIndexReader does not expose:
/// resolve-by-index, random rowid sampling and per-key readings.
class _IndexHandle {
  _IndexHandle._(this.dictionary, this.index, this.db);

  final Dictionary dictionary;
  final KeyIndexReader index;
  final Database db;

  MdictReader? _reader;
  bool _readerAttempted = false;
  bool? _hasReadings;

  static _IndexHandle? open(Dictionary dictionary, String dbPath) {
    Database? db;
    KeyIndexReader? index;
    try {
      db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      index = KeyIndexReader.open(dbPath);
      return _IndexHandle._(dictionary, index, db);
    } catch (_) {
      index?.close();
      db?.close();
      return null;
    }
  }

  Future<MdictReader?> _ensureReader() async {
    if (_readerAttempted) return _reader;
    _readerAttempted = true;
    try {
      final reader = MdictReader(dictionary.mdxPath);
      await reader.open(readKeys: false);
      _reader = reader;
    } catch (_) {
      _reader = null;
    }
    return _reader;
  }

  /// Python `_resolve_key`: first key matching either the raw or normalized
  /// form, in index order.
  String? resolveKey(String word) {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return null;
    try {
      final rows = db.select(
        'SELECT key FROM keys WHERE key = ? OR key_norm = ? '
        'ORDER BY idx LIMIT 1',
        <Object?>[trimmed, normKey(trimmed)],
      );
      if (rows.isEmpty) return null;
      return _stringOrNull(rows.first['key']);
    } on SqliteException {
      return null;
    }
  }

  /// Readings for an exact normalized query. [limit] null means unbounded,
  /// like Python's `reading_matches`.
  List<String> readingKeys(String queryNorm, {int? limit}) {
    if (_hasReadings == null) {
      try {
        _hasReadings = db
            .select(
              "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'",
            )
            .isNotEmpty;
      } on SqliteException {
        _hasReadings = false;
      }
    }
    if (_hasReadings != true) return const <String>[];
    try {
      final rows = limit == null
          ? db.select(
              'SELECT key FROM readings WHERE reading_norm = ?',
              <Object?>[queryNorm],
            )
          : db.select(
              'SELECT key FROM readings WHERE reading_norm = ? LIMIT ?',
              <Object?>[queryNorm, limit],
            );
      return <String>[
        for (final row in rows)
          if (row['key'] is String) row['key'] as String,
      ];
    } on SqliteException {
      return const <String>[];
    }
  }

  /// Python `_reading_for` against this dictionary's readings table.
  String? readingFor(String key) {
    try {
      final rows = db.select(
        'SELECT reading_norm FROM readings WHERE key = ? LIMIT 1',
        <Object?>[key],
      );
      if (rows.isEmpty) return null;
      final value = _stringOrNull(rows.first['reading_norm']);
      return (value != null && value.isNotEmpty) ? value : null;
    } on SqliteException {
      return null;
    }
  }

  /// Python `_sample_keys`: usable headwords sampled by rowid.
  List<String> sampleKeys(int limit, math.Random rng) {
    try {
      final stats = db.select(
        'SELECT MIN(rowid) AS lo, MAX(rowid) AS hi, COUNT(*) AS n FROM keys',
      );
      if (stats.isEmpty) return const <String>[];
      final row = stats.first;
      final low = _intOrNull(row['lo']);
      final high = _intOrNull(row['hi']);
      final total = _intOrNull(row['n']) ?? 0;
      if (total <= 0 || low == null || high == null) return const <String>[];

      final keys = <String>[];
      final seen = <String>{};
      void add(Object? raw) {
        final key = raw is String ? raw : null;
        if (key == null ||
            key.isEmpty ||
            seen.contains(key) ||
            !RecommendService.isUsableWord(key)) {
          return;
        }
        seen.add(key);
        keys.add(key);
      }

      if (total <= limit) {
        for (final sample in db.select('SELECT key FROM keys ORDER BY rowid')) {
          add(sample['key']);
          if (keys.length >= limit) break;
        }
        return keys;
      }

      var attempts = 0;
      final span = high - low + 1;
      while (keys.length < limit && attempts < limit * 12) {
        attempts++;
        // Dictionary rowid ranges stay far below 2^32; Random.nextInt caps at
        // 2^32 on the VM, so the span is safe here.
        final rowid = low + rng.nextInt(span);
        final sample = db.select(
          'SELECT key FROM keys WHERE rowid >= ? ORDER BY rowid LIMIT 1',
          <Object?>[rowid],
        );
        if (sample.isNotEmpty) add(sample.first['key']);
      }
      return keys;
    } on SqliteException {
      return const <String>[];
    }
  }

  String _resolveAlias(MdictReader reader, String html, int depth) {
    final trimmed = html.replaceAll('\x00', '').trim();
    if (depth >= 5 || !trimmed.startsWith('@@@LINK=')) return html;
    final target = trimmed.substring('@@@LINK='.length).trim();
    if (target.isEmpty) return html;
    final spans = index.spansForKey(target);
    if (spans.isEmpty) return html;
    String next;
    try {
      next = reader.header.encoding
          .decode(
            reader.readRecord(spans.first.recordStart, spans.first.recordEnd),
          )
          .replaceAll('\x00', '');
    } catch (_) {
      return html;
    }
    return _resolveAlias(reader, next, depth + 1);
  }

  /// Python `lookup_exact`: raw/normalized exact keys plus reading matches,
  /// with `@@@LINK=` aliases resolved and all duplicate payloads kept.
  Future<List<String>> payloadsFor(String word) async {
    final keys = <String>[];
    final seen = <String>{};
    for (final key in index.exactKeys(word, limit: 32)) {
      if (seen.add(key)) keys.add(key);
    }
    for (final key in readingKeys(normKey(word))) {
      if (seen.add(key)) keys.add(key);
    }
    if (keys.isEmpty) return const <String>[];

    final reader = await _ensureReader();
    if (reader == null) return const <String>[];

    final out = <String>[];
    final encoding = reader.header.encoding;
    for (final key in keys) {
      for (final span in index.spansForKey(key)) {
        String html;
        try {
          html = encoding
              .decode(reader.readRecord(span.recordStart, span.recordEnd))
              .replaceAll('\x00', '');
        } catch (_) {
          continue;
        }
        out.add(_resolveAlias(reader, html, 0));
      }
    }
    return out;
  }

  Future<void> close() async {
    final reader = _reader;
    _reader = null;
    if (reader != null) {
      try {
        await reader.close();
      } catch (_) {
        // A failed reader close must not mask a build error.
      }
    }
    try {
      index.close();
    } catch (_) {
      // Best effort.
    }
    try {
      db.close();
    } catch (_) {
      // Best effort.
    }
  }
}

// ---------------------------------------------------------------------------
// Internal row shapes.
// ---------------------------------------------------------------------------

class _SeedRow {
  const _SeedRow({
    required this.id,
    required this.word,
    required this.wordNorm,
    required this.dictId,
    required this.tag,
    required this.group,
    required this.coverage,
    required this.reading,
    required this.fanout,
    required this.relationCount,
  });

  final int id;
  final String word;
  final String wordNorm;
  final String dictId;
  final String tag;
  final String group;
  final int? coverage;
  final String? reading;
  final int fanout;
  final int relationCount;
}

class _RelationRow {
  const _RelationRow({
    required this.word,
    required this.wordNorm,
    required this.kind,
    required this.weight,
    required this.coverage,
    required this.reading,
    required this.dictId,
    required this.key,
  });

  final String word;
  final String wordNorm;
  final String kind;
  final double weight;
  final int? coverage;
  final String? reading;
  final String dictId;
  final String? key;
}

class _Candidate {
  const _Candidate({
    required this.key,
    required this.norm,
    required this.dictionary,
    required this.type,
  });

  final String key;
  final String norm;
  final Dictionary dictionary;
  final String type;
}

class _RelationCandidate {
  _RelationCandidate({
    required this.word,
    required this.wordNorm,
    required this.kind,
    required this.dictId,
    required this.key,
    required this.reading,
    required this.quality,
    required this.fanout,
  });

  final String word;
  final String wordNorm;
  final String kind;
  final String dictId;
  final String key;
  final String? reading;
  final double quality;
  final int fanout;
  int? coverage;
  double weight = 0;

  Map<String, Object?> toMap() => <String, Object?>{
    'word': word,
    'word_norm': wordNorm,
    'kind': kind,
    'weight': weight,
    'coverage': coverage,
    'reading': reading,
    'dict_id': dictId,
    'key': key,
  };
}

class _BuiltSeed {
  _BuiltSeed({
    required this.word,
    required this.wordNorm,
    required this.dictId,
    required this.tag,
    required this.group,
    required this.coverage,
    required this.reading,
    required this.fanout,
    required this.relations,
  });

  final String word;
  final String wordNorm;
  final String dictId;
  final String tag;
  final String group;
  final int? coverage;
  final String? reading;
  final int fanout;
  final List<_RelationCandidate> relations;
}

class _LiveCandidate {
  const _LiveCandidate(this.rank, this.word);
  final int rank;
  final String word;
}

class _LiveRow {
  const _LiveRow({required this.seed, required this.words});

  final Map<String, Object?> seed;
  final List<Map<String, Object?>> words;

  Map<String, Object?> toMap() => <String, Object?>{
    'seed': seed,
    'words': words,
    'live': true,
  };
}

// ---------------------------------------------------------------------------
// RecommendService.
// ---------------------------------------------------------------------------

/// Local daily word-cluster pool built from the user's dictionaries/indexes.
///
/// Faithful Dart port of `src/touitsu/core/recommend.py` and the recommend
/// endpoints in `src/touitsu/api/server.py`.
///
/// Port notes:
/// * Cards return the stored kana `reading` (plus dictionary/key metadata) and
///   intentionally do not derive inflected pitch/accent contours.
/// * [liveExplore] is asynchronous by necessity: reading entry bodies goes
///   through [MdictReader.open]. Every other public method is synchronous
///   SQLite/file work.
/// * Sampling uses Dart's [math.Random] seeded with the same SHA-1 prefix as
///   Python. The RNG stream is not identical to CPython's Mersenne Twister, so
///   a pool is deterministic per dictionary id but not byte-identical to a
///   desktop-built pool.
/// * Build output is written to a temp DB and swapped into place; source
///   MDX/MDD files are only ever opened read-only.
class RecommendService {
  RecommendService({
    required this.dataDir,
    required this.indexDir,
    WordFilter? wordFilter,
  }) : _wordFilter = wordFilter ?? _allowEveryWord;

  final String dataDir;
  final String indexDir;
  final WordFilter _wordFilter;

  /// The POS-gate cache mirrors Python's `_PosFilter.allowed` cache.
  final Map<String, bool> _wordAllowedCache = <String, bool>{};

  /// `<dataDir>/recommend.db`, the only file this service writes.
  String get databasePath => _joinPath(dataDir, 'recommend.db');

  String get readingsCachePath => _joinPath(dataDir, 'readings_cache.db');

  // ------------------------------------------------------------------ helpers

  bool _allowed(String word) {
    final cached = _wordAllowedCache[word];
    if (cached != null) return cached;
    bool result;
    try {
      result = _wordFilter(word);
    } catch (_) {
      // Python degrades to "allow" when the tokenizer cannot tag a word.
      result = true;
    }
    _wordAllowedCache[word] = result;
    return result;
  }

  Database? _openReadOnly(String path) {
    try {
      if (!File(path).existsSync()) return null;
      return sqlite3.open(path, mode: OpenMode.readOnly);
    } catch (_) {
      return null;
    }
  }

  Map<String, String> _readMeta(Database db) {
    final meta = <String, String>{};
    try {
      for (final row in db.select('SELECT k, v FROM meta')) {
        final key = _stringOrNull(row['k']);
        if (key == null) continue;
        meta[key] = _stringOrNull(row['v']) ?? '';
      }
    } on SqliteException {
      return <String, String>{};
    }
    return meta;
  }

  List<_SeedRow> _loadSeedRows(Database db) {
    final rows = db.select(
      'SELECT id, word, word_norm, dict_id, tag, grp, coverage, reading, '
      'fanout, relation_count FROM seeds ORDER BY word_norm',
    );
    return <_SeedRow>[
      for (final row in rows)
        _SeedRow(
          id: _intOrNull(row['id']) ?? 0,
          word: _stringOrNull(row['word']) ?? '',
          wordNorm: _stringOrNull(row['word_norm']) ?? '',
          dictId: _stringOrNull(row['dict_id']) ?? '',
          tag: _stringOrNull(row['tag']) ?? '',
          group: _stringOrNull(row['grp']) ?? '',
          coverage: _intOrNull(row['coverage']),
          reading: _stringOrNull(row['reading']),
          fanout: _intOrNull(row['fanout']) ?? 0,
          relationCount: _intOrNull(row['relation_count']) ?? 0,
        ),
    ];
  }

  List<_RelationRow> _relationRows(Database db, String srcNorm) {
    final rows = db.select(
      'SELECT word, word_norm, kind, weight, coverage, reading, dict_id, key '
      'FROM relations WHERE src_norm = ? ORDER BY weight DESC, word_norm',
      <Object?>[srcNorm],
    );
    return <_RelationRow>[
      for (final row in rows)
        _RelationRow(
          word: _stringOrNull(row['word']) ?? '',
          wordNorm: _stringOrNull(row['word_norm']) ?? '',
          kind: _stringOrNull(row['kind']) ?? '',
          weight: _doubleValue(row['weight']),
          coverage: _intOrNull(row['coverage']),
          reading: _stringOrNull(row['reading']),
          dictId: _stringOrNull(row['dict_id']) ?? '',
          key: _stringOrNull(row['key']),
        ),
    ];
  }

  Map<String, Object?> _seedCard(_SeedRow seed) => <String, Object?>{
    'word': seed.word,
    'word_norm': seed.wordNorm,
    'tag': seed.tag,
    'grp': seed.group,
    'coverage': seed.coverage,
    'reading': seed.reading,
  };

  int? _coverageOf(Map<String, int>? coverage, String wordNorm) =>
      coverage == null ? null : (coverage[wordNorm] ?? 0);

  /// Batch coverage lookup over the shared `frequency.db`.
  ///
  /// Returns null when the desktop `frequency.db` is absent (Python's
  /// `_coverage_for` returns None in that case); otherwise missing words are
  /// zero, exactly like a missing row in Python.
  Map<String, int>? _coverageBatch(List<String> words) {
    if (!File(coverageDbPath(dataDir)).existsSync()) return null;
    return coverageFor(dataDir: dataDir, words: words);
  }

  String? _readingFor(String key, _IndexHandle? handle, Database? cacheDb) {
    final primary = handle?.readingFor(key);
    if (primary != null) return primary;
    if (cacheDb == null) return null;
    try {
      final rows = cacheDb.select(
        'SELECT reading FROM readings_cache WHERE word = ? LIMIT 1',
        <Object?>[key],
      );
      if (rows.isEmpty) return null;
      final reading = _stringOrNull(rows.first['reading']);
      return (reading != null && reading.isNotEmpty) ? reading : null;
    } on SqliteException {
      return null;
    }
  }

  Future<Set<String>> _rawLinks(
    _IndexHandle handle,
    String word,
    Map<String, Set<String>> cache,
  ) async {
    final cacheKey = '${handle.dictionary.id}\u0000${normKey(word)}';
    final cached = cache[cacheKey];
    if (cached != null) return cached;
    List<String> hits;
    try {
      hits = await handle.payloadsFor(word);
    } catch (_) {
      hits = const <String>[];
    }
    final targets = targetsFromHtml(hits.join(), normKey(word));
    final links = <String>{for (final target in targets) normKey(target)};
    cache[cacheKey] = links;
    return links;
  }

  /// Prefer a learner dictionary for the card's export key.
  (String?, String?)? _exportTarget(
    String word,
    List<Dictionary> references,
    Map<String, _IndexHandle> handles,
  ) {
    for (final reference in references) {
      final handle = handles[reference.id];
      if (handle == null) continue;
      final key = handle.resolveKey(word);
      if (key != null && key.isNotEmpty) return (reference.id, key);
    }
    return null;
  }

  // ----------------------------------------------------------- public helpers

  /// Python `_targets_from_html`, exposed for tests and diagnostics.
  ///
  /// Extracts `href="entry://..."` targets, percent-decodes them, drops URL
  /// fragments and de-duplicates by [normKey], excluding the seed itself.
  static List<String> targetsFromHtml(String html, String seedNorm) {
    final out = <String>[];
    final seen = <String>{};
    for (final match in _entryHref.allMatches(html)) {
      final target = _unquote(match.group(2) ?? '').split('#').first.trim();
      if (target.isEmpty) continue;
      final targetNorm = normKey(target);
      if (targetNorm.isEmpty ||
          targetNorm == seedNorm ||
          seen.contains(targetNorm)) {
        continue;
      }
      seen.add(targetNorm);
      out.add(target);
    }
    return out;
  }

  /// Python `_usable_word`: 2–8 code points containing kana/kanji, not an
  /// all-digit word, and free of whitespace or URL/HTML punctuation.
  static bool isUsableWord(String word, {int minLen = 2, int maxLen = 8}) {
    final trimmed = word.trim();
    final length = trimmed.runes.length;
    if (trimmed.isEmpty || length < minLen || length > maxLen) return false;
    if (!_kanaKanji.hasMatch(trimmed)) return false;
    if (_isAllAsciiDigits(trimmed)) return false;
    if (_badWordChars.hasMatch(trimmed)) return false;
    return true;
  }

  /// Python `_weight`, exposed for tests and diagnostics.
  static double relationWeight(int fanout, int? coverage, String word) {
    var value = 1.0 / (1.0 + math.log(1.0 + math.max(0, fanout)));
    value *= 1.0 + math.min(coverage ?? 0, 8) * 0.08;
    value /= 1.0 + 0.12 * math.max(0, word.runes.length - 2);
    return _roundTo(value, 6);
  }

  // ------------------------------------------------------------------- status

  /// Cheap fingerprint of the pool inputs: dictionary ids/tags/paths, MDX and
  /// key-index mtimes, and the shared data files. Python uses `st_mtime_ns`;
  /// Dart exposes microseconds, which is enough for local stale detection.
  String dictSignature(List<Dictionary> dictionaries) {
    final parts = <String>[];
    final enabled = _enabledDictionaries(dictionaries);
    enabled.sort((a, b) => a.id.compareTo(b.id));
    for (final dictionary in enabled) {
      final tags = <String>[...dictionary.tags]..sort();
      parts.add('${dictionary.id}|${tags.join(',')}|${dictionary.mdxPath}');
      for (final candidate in <String>[
        dictionary.mdxPath,
        keyIndexPath(indexDir, dictionary.mdxPath),
      ]) {
        try {
          final stat = File(candidate).statSync();
          parts.add('${stat.modified.microsecondsSinceEpoch}');
        } on FileSystemException {
          // Missing inputs are simply absent from the fingerprint.
        } catch (_) {
          // Ignore permissions and other transient stat failures.
        }
      }
    }
    for (final name in const <String>[
      'config.json',
      'frequency.db',
      'readings_cache.db',
    ]) {
      final path = _joinPath(dataDir, name);
      try {
        if (!File(path).existsSync()) continue;
        final stat = File(path).statSync();
        parts.add('$name:${stat.modified.microsecondsSinceEpoch}');
      } on FileSystemException {
        // Ignored like the desktop helper.
      } catch (_) {
        // Ignored.
      }
    }
    return _digest(<Object?>[parts.join('\n')]);
  }

  Map<String, Object?> poolStatus({String? signature}) {
    final file = File(databasePath);
    if (!file.existsSync()) {
      return <String, Object?>{
        'ready': false,
        'built': false,
        'stale': false,
        'seeds': 0,
        'relations': 0,
        'built_at': null,
        'pool_version': null,
      };
    }
    Database? db;
    Map<String, String> meta;
    try {
      db = sqlite3.open(databasePath, mode: OpenMode.readOnly);
      meta = _readMeta(db);
    } catch (_) {
      return <String, Object?>{
        'ready': false,
        'built': false,
        'stale': true,
        'seeds': 0,
        'relations': 0,
        'built_at': null,
        'pool_version': null,
      };
    } finally {
      db?.close();
    }
    final built = meta.isNotEmpty;
    final stale =
        signature != null &&
        signature.isNotEmpty &&
        meta['signature'] != signature;
    return <String, Object?>{
      'ready': built,
      'built': built,
      'stale': stale,
      'seeds': int.tryParse(meta['seeds'] ?? '') ?? 0,
      'relations': int.tryParse(meta['relations'] ?? '') ?? 0,
      'built_at': meta['built_at'],
      'pool_version': meta['pool_version'],
    };
  }

  // -------------------------------------------------------------------- today

  Map<String, Object?> _todayNotReady(String day, int rotation) =>
      <String, Object?>{
        'ready': false,
        'day': day,
        'rotation': rotation,
        'clusters': const <Object?>[],
        'built_at': null,
        'pool_version': null,
      };

  List<String> _familiarWords(Object? familiar) {
    final out = <String>[];
    if (familiar is String) {
      for (final part in familiar.split(',')) {
        final word = part.trim();
        if (word.isNotEmpty) out.add(word);
      }
    } else if (familiar is Iterable) {
      for (final item in familiar) {
        final word = '${item ?? ''}'.trim();
        if (word.isNotEmpty) out.add(word);
      }
    }
    return out.take(kMaxFamiliar).toList();
  }

  /// Deterministic 2×5 selection from a built pool.
  ///
  /// Mirrors `select_today`: a familiar row plus a non-overlapping new row.
  /// A missing pool returns `ready: false` instead of throwing (the desktop
  /// HTTP layer returns the status object in that case). A readable pool
  /// without enough 5-card clusters also returns `ready: false` with an
  /// `error` message.
  Map<String, Object?> selectToday({
    String? day,
    int rotation = 0,
    Object? familiar,
  }) {
    final resolvedDay = (day != null && _dayPattern.hasMatch(day))
        ? day
        : _todayIso();
    final safeRotation = rotation.clamp(0, 9999).toInt();
    final familiarNorms = <String>[
      for (final word in _familiarWords(familiar))
        if (normKey(word).isNotEmpty) normKey(word),
    ];
    if (!File(databasePath).existsSync()) {
      return _todayNotReady(resolvedDay, safeRotation);
    }

    Database db;
    try {
      db = sqlite3.open(databasePath, mode: OpenMode.readOnly);
    } catch (_) {
      return _todayNotReady(resolvedDay, safeRotation);
    }
    try {
      final meta = _readMeta(db);
      final seeds = _loadSeedRows(db);
      final usable = <_SeedRow>[];
      final relationsByNorm = <String, List<_RelationRow>>{};
      for (final seed in seeds) {
        final relations = _relationRows(db, seed.wordNorm);
        if (relations.length >= 5) {
          relationsByNorm[seed.wordNorm] = relations;
          usable.add(seed);
        }
      }
      if (usable.isEmpty) {
        return <String, Object?>{
          ..._todayNotReady(resolvedDay, safeRotation),
          'error': '今日词单没有足够的词群关系',
        };
      }

      final familiarSeed = _pickFamiliar(
        usable,
        resolvedDay,
        safeRotation,
        familiarNorms,
      );
      final familiarCards = _pickCards(
        familiarSeed,
        relationsByNorm[familiarSeed.wordNorm] ?? const <_RelationRow>[],
        'familiar',
        resolvedDay,
        safeRotation,
      );
      final clusters = <Map<String, Object?>>[];
      if (familiarCards.length >= 5) {
        clusters.add(<String, Object?>{
          'kind': 'familiar',
          'seed': _seedCard(familiarSeed),
          'words': familiarCards.take(5).toList(),
        });
      }

      final used = <String>{familiarSeed.wordNorm};
      used.addAll(familiarCards.map((card) => card['word_norm'] as String));
      for (final seed in _newCandidates(
        usable,
        familiarSeed,
        resolvedDay,
        safeRotation,
      )) {
        if (used.contains(seed.wordNorm)) continue;
        final cards = _pickCards(
          seed,
          relationsByNorm[seed.wordNorm] ?? const <_RelationRow>[],
          'new',
          resolvedDay,
          safeRotation,
          exclude: used,
        );
        if (cards.length < 5) continue;
        clusters.add(<String, Object?>{
          'kind': 'new',
          'seed': _seedCard(seed),
          'words': cards.take(5).toList(),
        });
        break;
      }

      if (clusters.isEmpty) {
        return <String, Object?>{
          ..._todayNotReady(resolvedDay, safeRotation),
          'error': '今日词单没有足够的词群关系',
        };
      }
      return <String, Object?>{
        'ready': true,
        'day': resolvedDay,
        'rotation': safeRotation,
        'built_at': meta['built_at'],
        'pool_version': meta['pool_version'],
        'clusters': clusters,
      };
    } on SqliteException {
      return _todayNotReady(resolvedDay, safeRotation);
    } finally {
      db.close();
    }
  }

  /// Python `_pick_familiar`: recents first, then a rotated source type with
  /// the highest coverage, then any seed.
  _SeedRow _pickFamiliar(
    List<_SeedRow> seeds,
    String day,
    int rotation,
    List<String> familiarNorms,
  ) {
    final byNorm = <String, _SeedRow>{
      for (final seed in seeds) seed.wordNorm: seed,
    };
    for (final word in familiarNorms) {
      final hit = byNorm[word];
      if (hit != null) return hit;
    }

    final types = <String>{for (final seed in seeds) seed.tag}.toList()..sort();
    if (types.isNotEmpty) {
      final digest = _digest(<Object?>[day, rotation, 'familiar-type']);
      final start = int.parse(digest.substring(0, 8), radix: 16) % types.length;
      final ordered = <String>[
        ...types.sublist(start),
        ...types.sublist(0, start),
      ];
      for (final type in ordered) {
        final group = <_SeedRow>[
          for (final seed in seeds)
            if (seed.tag == type) seed,
        ];
        if (group.isEmpty) continue;
        return _maxSeed(group, day, rotation, 'familiar');
      }
    }
    return _maxSeed(seeds, day, rotation, 'familiar');
  }

  /// Python `max(group, key=(coverage, rank))`; keeps the first on a full tie.
  _SeedRow _maxSeed(
    List<_SeedRow> group,
    String day,
    int rotation,
    String salt,
  ) {
    var best = group.first;
    var bestCoverage = best.coverage ?? 0;
    var bestRank = _rank(day, rotation, <Object?>[salt, best.wordNorm]);
    for (final seed in group.skip(1)) {
      final coverage = seed.coverage ?? 0;
      final rank = _rank(day, rotation, <Object?>[salt, seed.wordNorm]);
      final better =
          coverage > bestCoverage ||
          (coverage == bestCoverage && rank.compareTo(bestRank) > 0);
      if (better) {
        best = seed;
        bestCoverage = coverage;
        bestRank = rank;
      }
    }
    return best;
  }

  /// Python `_new_candidates`: rotate the source type, then prefer seeds whose
  /// coverage is not above the familiar row's coverage. The familiar seed's
  /// own type is only used after every other type has been tried.
  List<_SeedRow> _newCandidates(
    List<_SeedRow> seeds,
    _SeedRow familiar,
    String day,
    int rotation,
  ) {
    final others = <_SeedRow>[
      for (final seed in seeds)
        if (seed.id != familiar.id) seed,
    ];
    if (others.isEmpty) return const <_SeedRow>[];

    int coverage(_SeedRow seed) => seed.coverage ?? 0;
    int compare(_SeedRow a, _SeedRow b) {
      final aAbove = coverage(a) > coverage(familiar) ? 1 : 0;
      final bAbove = coverage(b) > coverage(familiar) ? 1 : 0;
      if (aAbove != bAbove) return aAbove.compareTo(bAbove);
      final byCoverage = coverage(a).compareTo(coverage(b));
      if (byCoverage != 0) return byCoverage;
      return _rank(day, rotation, <Object?>[
        'new',
        a.wordNorm,
      ]).compareTo(_rank(day, rotation, <Object?>['new', b.wordNorm]));
    }

    final types = <String>{
      for (final seed in others)
        if (seed.tag != familiar.tag) seed.tag,
    }.toList()..sort();
    if (types.isNotEmpty) {
      final digest = _digest(<Object?>[day, rotation, 'type']);
      final start = int.parse(digest.substring(0, 8), radix: 16) % types.length;
      final orderedTypes = <String>[
        ...types.sublist(start),
        ...types.sublist(0, start),
      ];
      final pool = <_SeedRow>[];
      for (final type in orderedTypes) {
        final group = <_SeedRow>[
          for (final seed in others)
            if (seed.tag == type) seed,
        ]..sort(compare);
        pool.addAll(group);
      }
      // Same-type fallback only after every other type has been tried.
      pool.addAll(<_SeedRow>[
        for (final seed in others)
          if (seed.tag == familiar.tag) seed,
      ]);
      return pool;
    }
    return <_SeedRow>[...others]..sort(compare);
  }

  int _compareRelationsForSeed(
    _RelationRow a,
    _RelationRow b,
    String seedNorm,
    String day,
    int rotation,
  ) {
    final byWeight = b.weight.compareTo(a.weight);
    if (byWeight != 0) return byWeight;
    return _rank(day, rotation, <Object?>[
      seedNorm,
      a.wordNorm,
    ]).compareTo(_rank(day, rotation, <Object?>[seedNorm, b.wordNorm]));
  }

  /// Python `_pick_cards`: keep a mix of compound/thesaurus relations, then
  /// fill from anything left, never exceeding five cards.
  List<Map<String, Object?>> _pickCards(
    _SeedRow seed,
    List<_RelationRow> relations,
    String kind,
    String day,
    int rotation, {
    Set<String>? exclude,
  }) {
    final seen = <String>{...?exclude};
    final out = <Map<String, Object?>>[];
    final counts = <String, int>{};

    void add(_RelationRow relation) {
      if (!seen.add(relation.wordNorm)) return;
      counts[relation.kind] = (counts[relation.kind] ?? 0) + 1;
      out.add(<String, Object?>{
        'word': relation.word,
        'key': (relation.key == null || relation.key!.isEmpty)
            ? relation.word
            : relation.key,
        'word_norm': relation.wordNorm,
        'kind': relation.kind,
        'reading': relation.reading,
        'coverage': relation.coverage,
        'dict_id': relation.dictId,
        'source': 'dictionary',
      });
    }

    final limits = kind == 'familiar'
        ? const <String, int>{'compound': 3, 'thesaurus': 2}
        : const <String, int>{'thesaurus': 4, 'compound': 1};
    final order = kind == 'familiar'
        ? const <String>['compound', 'thesaurus']
        : const <String>['thesaurus', 'compound'];

    int compare(_RelationRow a, _RelationRow b) =>
        _compareRelationsForSeed(a, b, seed.wordNorm, day, rotation);

    for (final relationKind in order) {
      final rows = <_RelationRow>[
        for (final relation in relations)
          if (relation.kind == relationKind) relation,
      ]..sort(compare);
      for (final relation in rows) {
        if (out.length >= 5) return out;
        if ((counts[relationKind] ?? 0) >= (limits[relationKind] ?? 0)) {
          continue;
        }
        add(relation);
      }
    }
    final rest = <_RelationRow>[...relations]..sort(compare);
    for (final relation in rest) {
      if (out.length >= 5) break;
      add(relation);
    }
    return out;
  }

  // ------------------------------------------------------------------ explore

  Map<String, Object?> _exploreNotReady(int offset, int limit) =>
      <String, Object?>{
        'ready': false,
        'total': 0,
        'offset': offset,
        'limit': limit,
        'types': const <String, int>{},
        'built_at': null,
        'pool_version': null,
        'rows': const <Object?>[],
      };

  /// Paginated seed rows for the thesaurus/word-cluster explorer.
  ///
  /// Mirrors `explore`: kana-only queries match words/readings exactly (or by
  /// reading prefix at three or more kana), while kanji/mixed queries keep
  /// substring matching.
  ///
  /// The server's live-dictionary fallback is deliberately separate. To match
  /// `/api/recommend/explore`, call [liveExplore] when:
  /// `query.trim().length >= 2 && total == 0 &&
  /// (sourceType.isEmpty || sourceType == "thesaurus")`, then replace
  /// `rows` with the live rows sliced by offset/limit, set
  /// `total = liveRows.length`, `types["thesaurus"] = max(...)`, and
  /// `live = liveRows.isNotEmpty`.
  Map<String, Object?> explore({
    String sourceType = '',
    String query = '',
    int offset = 0,
    int limit = 12,
  }) {
    final safeOffset = offset < 0 ? 0 : offset;
    final safeLimit = limit < 1 ? 1 : (limit > 12 ? 12 : limit);
    final type = sourceType.trim();
    final queryNorm = normKey(query);
    if (!File(databasePath).existsSync()) {
      return _exploreNotReady(safeOffset, safeLimit);
    }

    Database db;
    try {
      db = sqlite3.open(databasePath, mode: OpenMode.readOnly);
    } catch (_) {
      return _exploreNotReady(safeOffset, safeLimit);
    }
    try {
      final meta = _readMeta(db);
      final seeds = _loadSeedRows(db);
      final typeCounts = <String, int>{};
      final rows = <({_SeedRow seed, List<_RelationRow> words})>[];

      for (final seed in seeds) {
        typeCounts[seed.tag] = (typeCounts[seed.tag] ?? 0) + 1;
        if (type.isNotEmpty && seed.tag != type) continue;
        final relations = _relationRows(db, seed.wordNorm);
        final List<_RelationRow> words;
        if (queryNorm.isNotEmpty) {
          final kanaOnly = !_hasBmpKanji(queryNorm);
          final kanaPrefix = kanaOnly && queryNorm.runes.length >= 3;

          bool readingMatch(String? reading, {bool exact = false}) {
            final normalized = normKey(reading ?? '');
            if (normalized.isEmpty) return false;
            if (exact) return queryNorm == normalized;
            return kanaPrefix
                ? normalized.startsWith(queryNorm)
                : queryNorm == normalized;
          }

          bool wordMatch(String wordNorm, String? reading) {
            if (!kanaOnly) return wordNorm.contains(queryNorm);
            if (kanaPrefix) {
              return wordNorm.startsWith(queryNorm) || readingMatch(reading);
            }
            return wordNorm == queryNorm || readingMatch(reading);
          }

          final seedHit = wordMatch(seed.wordNorm, seed.reading);
          final seedExact =
              queryNorm == seed.wordNorm ||
              (kanaOnly && readingMatch(seed.reading, exact: true));
          final relationExact = <_RelationRow>[
            for (final relation in relations)
              if (queryNorm == relation.wordNorm ||
                  (kanaOnly && readingMatch(relation.reading, exact: true)))
                relation,
          ];
          final matched = <_RelationRow>[
            for (final relation in relations)
              if (wordMatch(relation.wordNorm, relation.reading)) relation,
          ];
          if (!seedHit && matched.isEmpty) continue;
          // Exact seed matches keep the whole group; an exact related-word
          // match narrows the cards; a kana prefix keeps the seed's group.
          if (seedExact) {
            words = relations;
          } else if (relationExact.isNotEmpty) {
            words = relationExact;
          } else if (seedHit) {
            words = relations;
          } else {
            words = matched;
          }
        } else {
          words = relations;
        }
        rows.add((seed: seed, words: words));
      }

      // Interleave dictionary types so the first page shows breadth.
      final typeOrder = <String, int>{
        for (var i = 0; i < _sourceTypes.length; i++) _sourceTypes[i]: i,
      };
      final byType =
          <String, List<({_SeedRow seed, List<_RelationRow> words})>>{};
      for (final row in rows) {
        (byType[row.seed.tag] ??=
                <({_SeedRow seed, List<_RelationRow> words})>[])
            .add(row);
      }
      for (final group in byType.values) {
        group.sort((a, b) {
          final coverageA = a.seed.coverage ?? 0;
          final coverageB = b.seed.coverage ?? 0;
          if (coverageA != coverageB) return coverageB.compareTo(coverageA);
          return a.seed.wordNorm.compareTo(b.seed.wordNorm);
        });
      }
      final orderedTypes = byType.keys.toList()
        ..sort((a, b) {
          final orderA = typeOrder[a] ?? _sourceTypes.length;
          final orderB = typeOrder[b] ?? _sourceTypes.length;
          if (orderA != orderB) return orderA.compareTo(orderB);
          return a.compareTo(b);
        });
      final ordered = <({_SeedRow seed, List<_RelationRow> words})>[];
      var activeTypes = orderedTypes;
      while (activeTypes.isNotEmpty && ordered.length < rows.length) {
        final next = <String>[];
        for (final type in activeTypes) {
          final group = byType[type]!;
          if (group.isEmpty) continue;
          ordered.add(group.removeAt(0));
          next.add(type);
        }
        activeTypes = next;
      }

      final total = ordered.length;
      final from = safeOffset > total ? total : safeOffset;
      final to = from + safeLimit > total ? total : from + safeLimit;
      final page = <Map<String, Object?>>[
        for (final row in ordered.sublist(from, to))
          <String, Object?>{
            'seed': _seedCard(row.seed),
            'words': <Map<String, Object?>>[
              for (final relation in row.words)
                <String, Object?>{
                  'word': relation.word,
                  'word_norm': relation.wordNorm,
                  'kind': relation.kind,
                  'weight': relation.weight,
                  'coverage': relation.coverage,
                  'reading': relation.reading,
                  'dict_id': relation.dictId,
                  'key': relation.key,
                },
            ],
          },
      ];
      return <String, Object?>{
        'ready': true,
        'total': total,
        'offset': safeOffset,
        'limit': safeLimit,
        'types': typeCounts,
        'built_at': meta['built_at'],
        'pool_version': meta['pool_version'],
        'rows': page,
      };
    } on SqliteException {
      return _exploreNotReady(safeOffset, safeLimit);
    } finally {
      db.close();
    }
  }

  // --------------------------------------------------------------------- live

  List<_LiveCandidate> _liveCandidates(
    String query,
    List<Dictionary> thesauri,
    Map<String, _IndexHandle> handles,
    Database? cacheDb,
  ) {
    final trimmed = query.trim();
    final queryNorm = normKey(trimmed);
    if (queryNorm.isEmpty) return const <_LiveCandidate>[];

    final out = <_LiveCandidate>[];
    final seen = <String>{};
    void add(String? word, int rank) {
      final value = (word ?? '').trim();
      final normalized = normKey(value);
      if (normalized.isEmpty || !seen.add(normalized)) return;
      out.add(_LiveCandidate(rank, value));
    }

    add(trimmed, 0);

    void addDeinflections() {
      List<DeinflectCandidate> forms;
      try {
        forms = deinflect(trimmed);
      } catch (_) {
        return;
      }
      // Fewer rewrite steps are a better grammatical fit (切なく -> 切ない,
      // not 切る); the desktop sorts the hypotheses by trace length then word.
      forms.sort((a, b) {
        final byTrace = a.trace.length.compareTo(b.trace.length);
        if (byTrace != 0) return byTrace;
        return a.word.compareTo(b.word);
      });
      for (final form in forms) {
        add(form.word, 1);
      }
    }

    void addReadings() {
      for (final dictionary in thesauri) {
        final handle = handles[dictionary.id];
        if (handle == null) continue;
        for (final key in handle.readingKeys(queryNorm, limit: 20)) {
          add(key, 2);
        }
      }
    }

    // A kana query goes to the reading index first; a kanji query benefits
    // from deinflection first.
    if (_hasBmpKanji(trimmed)) {
      addDeinflections();
      addReadings();
    } else {
      addReadings();
      addDeinflections();
    }

    if (cacheDb != null) {
      try {
        final rows = cacheDb.select(
          'SELECT word FROM readings_cache WHERE reading = ? LIMIT 20',
          <Object?>[queryNorm],
        );
        for (final row in rows) {
          add(_stringOrNull(row['word']), 3);
        }
      } on SqliteException {
        // A missing cache table simply contributes no candidates.
      }
    }
    return out;
  }

  Future<Map<String, Object?>?> _buildLiveRow(
    String candidate,
    List<Dictionary> thesauri,
    Map<String, _IndexHandle> handles,
    Database? cacheDb,
  ) async {
    Map<String, Object?>? best;
    var bestQuality = double.negativeInfinity;
    var valid = 0;
    final linkCache = <String, Set<String>>{};

    for (final dictionary in thesauri) {
      final handle = handles[dictionary.id];
      if (handle == null) continue;
      final htmls = await handle.payloadsFor(candidate);
      final html = htmls.join();
      if (html.isEmpty) continue;
      final seedKey = handle.resolveKey(candidate);
      if (seedKey == null || seedKey.isEmpty) continue;
      final seedNorm = normKey(seedKey);
      final rawTargets = targetsFromHtml(html, seedNorm);
      if (rawTargets.length < 2 || rawTargets.length > kMaxFanout) continue;
      final seedLinks = <String>{
        for (final target in rawTargets) normKey(target),
      };

      final relations = <_RelationCandidate>[];
      final relationNorms = <String>{};
      var strong = 0;
      for (final target in rawTargets) {
        if (!isUsableWord(target)) continue;
        final display = handle.resolveKey(target);
        if (display == null || !isUsableWord(display)) continue;
        // Numbered headings (e.g. "0_凡例") are navigation, not words.
        if (_liveHeadingDigits.hasMatch(display)) continue;
        if (!_allowed(display)) continue;
        final targetNorm = normKey(display);
        if (targetNorm.isEmpty ||
            targetNorm == seedNorm ||
            relationNorms.contains(targetNorm)) {
          continue;
        }
        final targetLinks = await _rawLinks(handle, display, linkCache);
        final overlap = seedLinks.intersection(targetLinks).length;
        final reciprocal = targetLinks.contains(seedNorm);
        if (targetLinks.isNotEmpty && overlap < 2 && !reciprocal) continue;
        var quality = 1.0;
        if (targetLinks.isNotEmpty) {
          quality += math.min(overlap, 20) / 10.0;
          if (reciprocal) quality += 0.5;
        }
        relationNorms.add(targetNorm);
        relations.add(
          _RelationCandidate(
            word: display,
            wordNorm: targetNorm,
            kind: 'thesaurus',
            dictId: dictionary.id,
            key: display,
            reading: _readingFor(display, handle, cacheDb),
            quality: quality,
            fanout: rawTargets.length,
          ),
        );
        strong++;
        if (strong >= kMaxRelations) break;
      }
      if (relations.length < kMinRelations) continue;

      final coverage = _coverageBatch(<String>[
        seedNorm,
        for (final relation in relations) relation.wordNorm,
      ]);
      for (final relation in relations) {
        relation.coverage = _coverageOf(coverage, relation.wordNorm);
        relation.weight = _roundTo(
          relationWeight(relation.fanout, relation.coverage, relation.word) *
              relation.quality,
          6,
        );
      }
      relations.sort(_compareRelationCandidates);

      final row = <String, Object?>{
        'seed': <String, Object?>{
          'word': seedKey,
          'word_norm': seedNorm,
          'tag': _dictTag(dictionary),
          'grp': _dictGroup(dictionary),
          'coverage': _coverageOf(coverage, seedNorm),
          'reading': _readingFor(seedKey, handle, cacheDb),
        },
        'words': <Map<String, Object?>>[
          for (final relation in relations) relation.toMap(),
        ],
        'live': true,
      };
      // Prefer entries where most links survive the POS/word filter.
      final quality = relations.length - rawTargets.length * 0.25;
      if (quality > bestQuality) {
        bestQuality = quality;
        best = row;
      }
      valid++;
      if (valid >= 2) break;
    }
    return best;
  }

  int _compareRelationCandidates(_RelationCandidate a, _RelationCandidate b) {
    final byWeight = b.weight.compareTo(a.weight);
    if (byWeight != 0) return byWeight;
    final lengthA = a.word.runes.length;
    final lengthB = b.word.runes.length;
    if (lengthA != lengthB) return lengthA.compareTo(lengthB);
    return a.wordNorm.compareTo(b.wordNorm);
  }

  double _liveRowScore(_LiveRow row, String queryNorm) {
    final seed = row.seed;
    var score = 0.0;
    if (seed['word_norm'] == queryNorm) score += 4.0;
    final reading = normKey(_stringOrNull(seed['reading']) ?? '');
    if (reading.isNotEmpty && reading == queryNorm) score += 3.0;
    if (_hasBmpKanji(_stringOrNull(seed['word']) ?? '')) score += 1.0;
    final coverage = _intOrNull(seed['coverage']) ?? 0;
    score += math.min(coverage, 30) / 100.0;
    score += row.words.length / 1000.0;
    return score;
  }

  /// Search the enabled thesaurus dictionaries for a word on demand.
  ///
  /// Mirrors the server's live fallback for the explorer: the daily pool is a
  /// sample, so a query outside it is resolved against the dictionaries
  /// directly using the same link/overlap/quality filtering.
  ///
  /// [dictionaries] must be supplied by the caller (the service has no
  /// catalogue database); it is filtered to enabled/available entries and to
  /// thesaurus tags. Returns `{query, rows, live}` and keeps the desktop
  /// default of one row. The `Future` return is the one necessary API change:
  /// entry bodies are read through [MdictReader.open], which is asynchronous.
  /// Pass already-built key indexes or accept empty rows while an index is
  /// missing.
  Future<Map<String, Object?>> liveExplore({
    required String query,
    List<Dictionary>? dictionaries,
    String? readingsCacheDb,
  }) async {
    final trimmed = query.trim();
    final result = <String, Object?>{
      'query': trimmed,
      'rows': <Map<String, Object?>>[],
      'live': false,
    };
    if (trimmed.isEmpty) return result;

    final enabled = _enabledDictionaries(dictionaries ?? const <Dictionary>[]);
    final thesauri = <Dictionary>[
      for (final dictionary in enabled)
        if (dictionary.tags.contains('thesaurus')) dictionary,
    ];
    if (thesauri.isEmpty) return result;

    final handles = <String, _IndexHandle>{};
    Database? cacheDb;
    try {
      for (final dictionary in thesauri) {
        try {
          final dbPath = await ensureKeyIndex(
            mdxPath: dictionary.mdxPath,
            indexDir: indexDir,
          );
          final handle = _IndexHandle.open(dictionary, dbPath);
          if (handle != null) handles[dictionary.id] = handle;
        } catch (_) {
          // One broken index/thesaurus must not disable the live path.
        }
      }
      cacheDb = _openReadOnly(readingsCacheDb ?? readingsCachePath);

      final candidates = _liveCandidates(trimmed, thesauri, handles, cacheDb);
      const maxRows = 1;
      final cap = math.max(3, maxRows * 2);
      final rows = <_LiveRow>[];
      final seen = <String>{};
      for (final candidate in candidates.take(cap)) {
        final built = await _buildLiveRow(
          candidate.word,
          thesauri,
          handles,
          cacheDb,
        );
        if (built == null) continue;
        final seed = built['seed'] as Map<String, Object?>;
        final norm = _stringOrNull(seed['word_norm']) ?? '';
        if (norm.isEmpty || !seen.add(norm)) continue;
        rows.add(
          _LiveRow(
            seed: seed,
            words: (built['words'] as List).cast<Map<String, Object?>>(),
          ),
        );
      }

      // Stable descending score, then de-duplicate rows whose card sets
      // overlap by 60% or more (Jaccard).
      final indexed = <(int, _LiveRow)>[
        for (var i = 0; i < rows.length; i++) (i, rows[i]),
      ];
      indexed.sort((a, b) {
        final byScore = _liveRowScore(
          b.$2,
          normKey(trimmed),
        ).compareTo(_liveRowScore(a.$2, normKey(trimmed)));
        if (byScore != 0) return byScore;
        return a.$1.compareTo(b.$1);
      });
      final deduped = <_LiveRow>[];
      for (final entry in indexed) {
        final words = <String>{
          for (final word in entry.$2.words)
            _stringOrNull(word['word_norm']) ?? '',
        };
        var overlaps = false;
        for (final other in deduped) {
          final otherWords = <String>{
            for (final word in other.words)
              _stringOrNull(word['word_norm']) ?? '',
          };
          final intersection = words.intersection(otherWords).length;
          final union = words.union(otherWords).length;
          if (intersection / math.max(1, union) >= 0.6) {
            overlaps = true;
            break;
          }
        }
        if (overlaps) continue;
        deduped.add(entry.$2);
        if (deduped.length >= maxRows) break;
      }
      result['rows'] = <Map<String, Object?>>[
        for (final row in deduped) row.toMap(),
      ];
      result['live'] = deduped.isNotEmpty;
      return result;
    } finally {
      for (final handle in handles.values) {
        await handle.close();
      }
      cacheDb?.close();
    }
  }

  // -------------------------------------------------------------------- build

  Future<void> _closeHandles(Map<String, _IndexHandle> handles) async {
    final pending = handles.values.toList();
    handles.clear();
    for (final handle in pending) {
      await handle.close();
    }
  }

  /// Build `recommend.db` from enabled thesaurus dictionaries.
  ///
  /// The build is seed-first: sample headwords from the enabled source key
  /// indexes, resolve their explicit thesaurus links, then add prefix/suffix
  /// compounds from up to four reference dictionaries. It never scans every
  /// entry and never stores entry bodies.
  ///
  /// [dictionaries] is filtered to enabled/available entries here as well, so
  /// callers may pass the full catalogue. [checkCancelled] must throw to abort
  /// (the build then removes its temp DB); it is called between candidates,
  /// between index builds and between written seeds.
  Future<RecommendBuildResult> buildPool({
    required List<Dictionary> dictionaries,
    void Function(RecommendBuildProgress)? onProgress,
    void Function()? checkCancelled,
    String? readingsCacheDb,
  }) async {
    void progress(String phase, int done, int total) {
      onProgress?.call(
        RecommendBuildProgress(phase: phase, done: done, total: total),
      );
    }

    final enabled = _enabledDictionaries(dictionaries);
    final thesauri = <Dictionary>[
      for (final dictionary in enabled)
        if (dictionary.tags.contains('thesaurus')) dictionary,
    ];
    if (thesauri.isEmpty) {
      throw StateError('没有可用的类语词典：请导入并启用带「类语」标签的词典');
    }
    final references = _pickReferenceDicts(enabled);
    final sources = _pickSeedSources(enabled);

    final handles = <String, _IndexHandle>{};
    Database? cacheDb;
    final linkCache = <String, Set<String>>{};
    try {
      // Make sure indexes exist before fingerprinting the inputs; otherwise
      // the first build would immediately look stale.
      final indexedIds = <String>{};
      for (final dictionary in <Dictionary>[
        ...thesauri,
        ...references,
        ...sources,
      ]) {
        if (!indexedIds.add(dictionary.id)) continue;
        checkCancelled?.call();
        try {
          final dbPath = await ensureKeyIndex(
            mdxPath: dictionary.mdxPath,
            indexDir: indexDir,
            checkCancelled: checkCancelled,
          );
          final handle = _IndexHandle.open(dictionary, dbPath);
          if (handle != null) handles[dictionary.id] = handle;
        } catch (_) {
          // A broken dictionary simply contributes no candidates/relations,
          // but a cancellation raised while building its index must propagate
          // instead of being swallowed here.
          checkCancelled?.call();
        }
      }
      cacheDb = _openReadOnly(readingsCacheDb ?? readingsCachePath);

      // ---------------------------------------------------------- candidates
      final candidates = <_Candidate>[];
      final seenCandidates = <String>{};
      for (final dictionary in sources) {
        final handle = handles[dictionary.id];
        if (handle == null) continue;
        final seedHex = _digest(<Object?>[
          'seed',
          dictionary.id,
        ]).substring(0, 12);
        final rng = math.Random(int.parse(seedHex, radix: 16));
        final keys = handle.sampleKeys(kSamplePerSource, rng);
        for (final key in keys) {
          final normalized = normKey(key);
          if (normalized.isEmpty || seenCandidates.contains(normalized)) {
            continue;
          }
          if (!_allowed(key)) continue;
          seenCandidates.add(normalized);
          candidates.add(
            _Candidate(
              key: key,
              norm: normalized,
              dictionary: dictionary,
              type: _sourceTypeOf(dictionary) ?? _dictTag(dictionary),
            ),
          );
        }
      }
      final totalCandidates = candidates.length;

      // -------------------------------------------------------------- seeds
      final seeds = <String, _BuiltSeed>{};
      var processed = 0;
      for (final candidate in candidates) {
        checkCancelled?.call();
        processed++;
        final sourceHandle = handles[candidate.dictionary.id];
        if (sourceHandle == null) continue;

        // The seed may come from a ja_ja/ja_zh/dual dictionary; its thesaurus
        // relations are looked up independently, so the row keeps the source
        // dictionary's type while the cards stay semantic.
        Dictionary? relationDict;
        _IndexHandle? relationHandle;
        var rawTargets = const <String>[];
        var fanout = 0;
        for (final thesaurus in thesauri) {
          final handle = handles[thesaurus.id];
          if (handle == null) continue;
          final hits = await handle.payloadsFor(candidate.key);
          final targets = targetsFromHtml(hits.join(), candidate.norm);
          if (targets.length >= 2 && targets.length <= kMaxFanout) {
            relationDict = thesaurus;
            relationHandle = handle;
            rawTargets = targets;
            fanout = targets.length;
            break;
          }
        }
        final seedLinks = <String>{
          for (final target in rawTargets) normKey(target),
        };

        final relationCandidates = <_RelationCandidate>[];
        final relationNorms = <String>{};
        var strong = 0;
        if (relationDict != null && relationHandle != null) {
          for (final target in rawTargets) {
            if (!isUsableWord(target)) continue;
            final display = relationHandle.resolveKey(target);
            if (display == null || !isUsableWord(display)) continue;
            if (!_allowed(display)) continue;
            final targetNorm = normKey(display);
            if (targetNorm.isEmpty ||
                targetNorm == candidate.norm ||
                relationNorms.contains(targetNorm)) {
              continue;
            }
            final targetLinks = await _rawLinks(
              relationHandle,
              display,
              linkCache,
            );
            final overlap = seedLinks.intersection(targetLinks).length;
            final reciprocal = targetLinks.contains(candidate.norm);
            // A target in the same thesaurus cluster shares many outgoing
            // links; a hub with one incidental link is dropped. Leaf entries
            // with no links are kept because there is nothing to compare.
            if (targetLinks.isNotEmpty && overlap < 2 && !reciprocal) continue;
            var quality = 1.0;
            if (targetLinks.isNotEmpty) {
              quality += math.min(overlap, 20) / 10.0;
              if (reciprocal) quality += 0.5;
            }
            final export = _exportTarget(display, references, handles);
            relationNorms.add(targetNorm);
            relationCandidates.add(
              _RelationCandidate(
                word: display,
                wordNorm: targetNorm,
                kind: 'thesaurus',
                dictId: export?.$1 ?? relationDict.id,
                key: export?.$2 ?? display,
                reading: _readingFor(display, relationHandle, cacheDb),
                quality: quality,
                fanout: fanout,
              ),
            );
            strong++;
            if (strong >= kMaxRelations) break;
          }
        }

        // Word-family compounds from reference dictionaries: cheap index range
        // queries, never body scans.
        for (final reference in references) {
          final handle = handles[reference.id];
          if (handle == null) continue;
          for (final mode in const <String>['prefix', 'suffix']) {
            List<String> keys;
            try {
              keys = mode == 'prefix'
                  ? handle.index.prefixKeys(candidate.key, limit: 8)
                  : handle.index.suffixKeys(candidate.key, limit: 8);
            } catch (_) {
              continue;
            }
            for (final key in keys) {
              if (!isUsableWord(key)) continue;
              if (!_allowed(key)) continue;
              final targetNorm = normKey(key);
              if (targetNorm.isEmpty ||
                  targetNorm == candidate.norm ||
                  relationNorms.contains(targetNorm)) {
                continue;
              }
              relationNorms.add(targetNorm);
              relationCandidates.add(
                _RelationCandidate(
                  word: key,
                  wordNorm: targetNorm,
                  kind: 'compound',
                  dictId: reference.id,
                  key: key,
                  reading: _readingFor(key, handle, cacheDb),
                  quality: 1.0,
                  fanout: fanout,
                ),
              );
            }
          }
        }

        if (relationCandidates.length < kMinRelations) continue;

        final coverage = _coverageBatch(<String>[
          candidate.norm,
          for (final relation in relationCandidates) relation.wordNorm,
        ]);
        for (final relation in relationCandidates) {
          relation.coverage = _coverageOf(coverage, relation.wordNorm);
          final base = relationWeight(
            relation.fanout,
            relation.coverage,
            relation.word,
          );
          relation.weight = relation.kind == 'thesaurus'
              ? _roundTo(base * relation.quality, 6)
              : base;
        }
        final ordered = <_RelationCandidate>[...relationCandidates]
          ..sort(_compareRelationCandidates);
        final limited = ordered.length > kMaxRelations
            ? ordered.sublist(0, kMaxRelations)
            : ordered;

        final built = _BuiltSeed(
          word: candidate.key,
          wordNorm: candidate.norm,
          dictId: candidate.dictionary.id,
          tag: candidate.type,
          group: _dictGroup(candidate.dictionary),
          coverage: _coverageOf(coverage, candidate.norm),
          reading: _readingFor(candidate.key, sourceHandle, cacheDb),
          fanout: fanout,
          relations: limited,
        );
        final prior = seeds[candidate.norm];
        if (prior == null || limited.length > prior.relations.length) {
          seeds[candidate.norm] = built;
        }
        progress('抽取词典关系', processed, math.max(1, totalCandidates));
      }

      // Balance the pool across source dictionary types so the daily rotation
      // can show 类语/国语/日中/双解/… rather than a thesaurus-only list.
      final byType = <String, List<_BuiltSeed>>{};
      for (final seed in seeds.values) {
        (byType[seed.tag] ??= <_BuiltSeed>[]).add(seed);
      }
      for (final rows in byType.values) {
        rows.sort(
          (a, b) => _digest(<Object?>[
            'pool',
            a.wordNorm,
          ]).compareTo(_digest(<Object?>['pool', b.wordNorm])),
        );
      }
      final seedRows = <_BuiltSeed>[];
      var activeTypes = <String>[
        for (final type in _sourceTypes)
          if ((byType[type]?.isNotEmpty ?? false)) type,
      ];
      while (activeTypes.isNotEmpty && seedRows.length < kMaxSeeds) {
        final next = <String>[];
        for (final type in activeTypes) {
          final rows = byType[type]!;
          if (rows.isEmpty) continue;
          seedRows.add(rows.removeAt(0));
          if (seedRows.length >= kMaxSeeds) break;
          next.add(type);
        }
        activeTypes = next;
      }
      if (seedRows.isEmpty) {
        throw StateError('没有抽取到足够的词群关系；请确认类语词典与索引可用');
      }

      // Close index readers before fingerprinting/writing, like the desktop
      // builder (also avoids holding files open during the Windows swap).
      await _closeHandles(handles);
      cacheDb?.close();
      cacheDb = null;

      final signature = dictSignature(dictionaries);
      final builtAt = _isoSeconds(DateTime.now());
      final version = _digest(<Object?>[
        signature,
        builtAt,
        seedRows.length,
      ]).substring(0, 16);
      final path = databasePath;
      final target = File(path);
      await target.parent.create(recursive: true);
      final tmp = File(_tmpPathFor(path));
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {
          // A stale temp file that cannot be removed fails at open below.
        }
      }

      var totalRelations = 0;
      Database? outDb;
      var inTransaction = false;
      try {
        outDb = sqlite3.open(tmp.path);
        outDb.execute('PRAGMA journal_mode=OFF');
        outDb.execute('PRAGMA synchronous=OFF');
        outDb.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
        outDb.execute(
          'CREATE TABLE seeds('
          'id INTEGER PRIMARY KEY, word TEXT, word_norm TEXT UNIQUE, '
          'dict_id TEXT, tag TEXT, grp TEXT, coverage INTEGER, reading TEXT, '
          'fanout INTEGER, relation_count INTEGER)',
        );
        outDb.execute(
          'CREATE TABLE relations('
          'src_norm TEXT, word TEXT, word_norm TEXT, kind TEXT, weight REAL, '
          'coverage INTEGER, reading TEXT, dict_id TEXT, key TEXT, '
          'PRIMARY KEY(src_norm, word_norm, kind))',
        );
        outDb.execute('BEGIN');
        inTransaction = true;
        for (var index = 0; index < seedRows.length; index++) {
          checkCancelled?.call();
          final seed = seedRows[index];
          final id = index + 1;
          outDb.execute(
            'INSERT INTO seeds(id, word, word_norm, dict_id, tag, grp, '
            'coverage, reading, fanout, relation_count) '
            'VALUES(?,?,?,?,?,?,?,?,?,?)',
            <Object?>[
              id,
              seed.word,
              seed.wordNorm,
              seed.dictId,
              seed.tag,
              seed.group,
              seed.coverage,
              seed.reading,
              seed.fanout,
              seed.relations.length,
            ],
          );
          for (final relation in seed.relations) {
            outDb.execute(
              'INSERT INTO relations(src_norm, word, word_norm, kind, '
              'weight, coverage, reading, dict_id, key) '
              'VALUES(?,?,?,?,?,?,?,?,?)',
              <Object?>[
                seed.wordNorm,
                relation.word,
                relation.wordNorm,
                relation.kind,
                relation.weight,
                relation.coverage,
                relation.reading,
                relation.dictId,
                relation.key,
              ],
            );
            totalRelations++;
          }
          progress('写入词池', id, seedRows.length);
        }
        final meta = <String, String>{
          'built_at': builtAt,
          'signature': signature,
          'pool_version': version,
          'seeds': '${seedRows.length}',
          'relations': '$totalRelations',
        };
        final insertMeta = outDb.prepare('INSERT INTO meta VALUES(?,?)');
        try {
          for (final entry in meta.entries) {
            insertMeta.execute(<Object?>[entry.key, entry.value]);
          }
        } finally {
          insertMeta.close();
        }
        outDb.execute('CREATE INDEX idx_rel_src ON relations(src_norm)');
        outDb.execute('COMMIT');
        inTransaction = false;
      } catch (_) {
        if (outDb != null && inTransaction) {
          try {
            outDb.execute('ROLLBACK');
          } catch (_) {
            // The transaction may already be gone.
          }
        }
        outDb?.close();
        outDb = null;
        await _deleteQuietly(tmp);
        rethrow;
      } finally {
        outDb?.close();
      }

      await _replaceWithRetry(tmp, target);
      return RecommendBuildResult(
        seeds: seedRows.length,
        relations: totalRelations,
        path: path,
      );
    } finally {
      await _closeHandles(handles);
      cacheDb?.close();
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best effort: the temp file may be locked.
    }
  }

  /// Atomic-ish swap. POSIX rename replaces; on Windows a locked target makes
  /// rename fail, so delete-and-retry mirrors the desktop's 12×250 ms loop.
  Future<void> _replaceWithRetry(File tmp, File target) async {
    Object? lastError;
    for (var attempt = 0; attempt < 12; attempt++) {
      try {
        await tmp.rename(target.path);
        return;
      } catch (error) {
        lastError = error;
        if (Platform.isWindows && await target.exists() && await tmp.exists()) {
          try {
            await target.delete();
            await tmp.rename(target.path);
            return;
          } catch (retryError) {
            lastError = retryError;
          }
        }
        if (attempt < 11) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    }
    throw lastError ?? FileSystemException('无法替换词池文件', target.path);
  }
}
