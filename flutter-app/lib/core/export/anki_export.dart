import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import '../index/key_index.dart';
import '../japanese/normalize.dart';
import '../mdict/mdict_reader.dart';
import '../models/dictionary.dart';
import '../text/html_text.dart';
import '../unidic/kanji.dart';

const int _maxItems = 500;
const int _maxDefinitionChars = 12000;
const int _maxTotalAudioBytes = 50 * 1024 * 1024;

const List<String> _csvColumns = [
  'Word',
  'Reading',
  'Definition',
  'Dictionary',
  'Tags',
  'Audio',
];

/// Desktop-compatible kana test: hiragana/katakana, ー, ・, 〜, ～, whitespace.
final RegExp _isKana = RegExp(r'^[぀-ヿー・〜～\s]+$');

/// First ``sound://`` reference or ``<audio|source src="...">`` in entry HTML.
final RegExp _audioRef = RegExp(
  r'''(?:sound://|<(?:audio|source)\b[^>]*?\bsrc=["'])([^"'\s>]+)''',
  caseSensitive: false,
);

final RegExp _audioExtension = RegExp(
  r'^\.(mp3|wav|ogg|m4a|spx|aac|opus|flac)$',
  caseSensitive: false,
);

final RegExp _leadingSlashes = RegExp(r'^/+');

/// One selected dictionary entry to export.
class AnkiExportItem {
  const AnkiExportItem(this.dictId, this.key);

  final String dictId;
  final String key;
}

/// CSV (or CSV+media ZIP) produced by [exportAnki].
class AnkiExportResult {
  const AnkiExportResult({
    required this.bytes,
    required this.filename,
    required this.mimeType,
    required this.notes,
    required this.audio,
    required this.missing,
  });

  final Uint8List bytes;
  final String filename;
  final String mimeType;
  final int notes;
  final int audio;

  /// Entries that could not be exported, formatted as ``dictId:key``.
  final List<String> missing;
}

/// Export selected `{dictId, key}` entries as Anki-importable CSV.
///
/// Mirrors the desktop `touitsu.core.export.anki_export`: the CSV is plain
/// text, not dictionary HTML, and optional media is packed into a ZIP with
/// Anki's `[sound:filename]` references. Source dictionaries are only read.
Future<AnkiExportResult> exportAnki({
  required List<AnkiExportItem> items,
  required List<Dictionary> dictionaries,
  required String indexDir,
  required bool includeAudio,
}) async {
  if (items.isEmpty) {
    throw ArgumentError('没有选择词条');
  }

  final selected = <AnkiExportItem>[];
  final seen = <String>{};
  for (final item in items) {
    final dictId = item.dictId;
    final key = item.key.trim();
    if (dictId.isEmpty || key.isEmpty || !seen.add('$dictId\u0000$key')) {
      continue;
    }
    selected.add(AnkiExportItem(dictId, key));
  }
  if (selected.isEmpty) {
    throw ArgumentError('没有有效词条');
  }
  if (selected.length > _maxItems) {
    throw ArgumentError('一次最多导出 $_maxItems 条词条');
  }

  final byId = {
    for (final dictionary in dictionaries) dictionary.id: dictionary,
  };
  final missing = <String>[];
  final rows = <List<String>>[];
  final media = <String, Uint8List>{};
  var totalAudio = 0;

  final mdxCache = _MdictCache();
  final indexCache = _IndexCache();
  final readingsCache = _ReadingsCache();
  try {
    for (final item in selected) {
      final dictionary = byId[item.dictId];
      if (dictionary == null) {
        missing.add('${item.dictId}:${item.key}');
        continue;
      }

      List<String>? parts;
      try {
        parts = await _entryParts(
          dictionary,
          item.key,
          indexDir,
          mdxCache,
          indexCache,
        );
      } catch (_) {
        // A broken record or index is reported instead of aborting the batch.
        parts = null;
      }
      if (parts == null || parts.isEmpty) {
        missing.add('${item.dictId}:${item.key}');
        continue;
      }

      final html = parts.join('<hr>');
      var audio = '';
      if (includeAudio) {
        final match = _audioRef.firstMatch(html);
        final resourceName = match == null
            ? ''
            : _normalizeResourceName(match.group(1) ?? '');
        if (resourceName.isNotEmpty) {
          final data = await _findAudio(dictionary, resourceName, mdxCache);
          if (data != null && data.isNotEmpty) {
            final name = _audioName(item.dictId, resourceName);
            if (media.containsKey(name)) {
              // The same resource was already packed for another entry.
              audio = '[sound:$name]';
            } else if (totalAudio + data.length <= _maxTotalAudioBytes) {
              media[name] = data;
              totalAudio += data.length;
              audio = '[sound:$name]';
            }
          }
        }
      }

      rows.add([
        item.key,
        _readingFor(dictionary, item.key, indexDir, readingsCache),
        htmlToText(html, maxChars: _maxDefinitionChars),
        dictionary.name,
        dictionary.tags.join(' '),
        audio,
      ]);
    }
  } finally {
    readingsCache.close();
    indexCache.close();
    await mdxCache.close();
  }

  final csv = buildAnkiCsv(rows);
  final stamp = _timestamp(DateTime.now());
  if (!includeAudio) {
    return AnkiExportResult(
      bytes: csv,
      filename: 'touitsu-anki-$stamp.csv',
      mimeType: 'text/csv; charset=utf-8',
      notes: rows.length,
      audio: 0,
      missing: missing,
    );
  }

  final archive = Archive()..add(ArchiveFile.bytes('anki.csv', csv));
  for (final entry in media.entries) {
    archive.add(ArchiveFile.bytes('media/${entry.key}', entry.value));
  }
  archive.add(
    ArchiveFile.string('README.txt', _readme(rows.length, media.length)),
  );
  final zipBytes = ZipEncoder().encodeBytes(archive);
  return AnkiExportResult(
    bytes: zipBytes,
    filename: 'touitsu-anki-$stamp.zip',
    mimeType: 'application/zip',
    notes: rows.length,
    audio: media.length,
    missing: missing,
  );
}

/// Serialize Anki rows into UTF-8 CSV with a BOM, header and LF endings.
///
/// [rows] hold the six data columns; the export header is prepended. Exposed
/// so the CSV quoting rules can be checked in isolation.
Uint8List buildAnkiCsv(List<List<String>> rows) {
  final buffer = StringBuffer('\uFEFF')
    ..write(_csvColumns.join(','))
    ..write('\n');
  for (final row in rows) {
    for (var i = 0; i < _csvColumns.length; i++) {
      if (i > 0) buffer.write(',');
      buffer.write(_csvField(i < row.length ? row[i] : ''));
    }
    buffer.write('\n');
  }
  return Uint8List.fromList(utf8.encode(buffer.toString()));
}

String _csvField(String value) {
  final needsQuotes =
      value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r');
  if (!needsQuotes) return value;
  return '"${value.replaceAll('"', '""')}"';
}

Future<List<String>?> _entryParts(
  Dictionary dictionary,
  String key,
  String indexDir,
  _MdictCache mdxCache,
  _IndexCache indexCache,
) async {
  if (dictionary.mdxPath.isEmpty) return null;
  final index = indexCache.open(keyIndexPath(indexDir, dictionary.mdxPath));
  if (index == null) return null;
  final spans = index.spansForKey(key);
  if (spans.isEmpty) return null;
  final reader = await mdxCache.openMdx(dictionary.mdxPath);
  if (reader == null) return null;
  final encoding = reader.header.encoding;
  return [
    for (final span in spans)
      encoding
          .decode(reader.readRecord(span.recordStart, span.recordEnd))
          .replaceAll('\x00', ''),
  ];
}

String _readingFor(
  Dictionary dictionary,
  String key,
  String indexDir,
  _ReadingsCache cache,
) {
  if (_isKana.hasMatch(key)) return katakanaToHiragana(key);
  if (!hasKanji(key) || dictionary.mdxPath.isEmpty) return '';

  final dbPath = keyIndexPath(indexDir, dictionary.mdxPath);
  final db = cache.open(dbPath);
  if (db == null || !cache.hasReadings(dbPath, db)) return '';
  try {
    final rows = db.select(
      'SELECT reading_norm FROM readings WHERE key = ? LIMIT 1',
      [key],
    );
    if (rows.isEmpty) return '';
    final value = rows.first['reading_norm'];
    return value is String ? value : '';
  } on SqliteException {
    return '';
  }
}

String _normalizeResourceName(String ref) {
  var name = _urlDecode(ref).trim();
  final lower = name.toLowerCase();
  if (lower.startsWith('sound://')) {
    name = name.substring(8);
  } else if (lower.startsWith('file://')) {
    name = name.substring(7);
  } else if (lower.startsWith('file:')) {
    name = name.substring(5);
  }
  return name.replaceAll('\\', '/').replaceFirst(_leadingSlashes, '');
}

/// Tolerant percent-decoder matching Python's ``urllib.parse.unquote``:
/// invalid escapes stay literal and malformed UTF-8 is replaced.
String _urlDecode(String input) {
  final out = StringBuffer();
  var i = 0;
  while (i < input.length) {
    if (input.codeUnitAt(i) == 0x25 &&
        i + 2 < input.length &&
        _isHexDigit(input.codeUnitAt(i + 1)) &&
        _isHexDigit(input.codeUnitAt(i + 2))) {
      final bytes = <int>[];
      while (i + 2 < input.length &&
          input.codeUnitAt(i) == 0x25 &&
          _isHexDigit(input.codeUnitAt(i + 1)) &&
          _isHexDigit(input.codeUnitAt(i + 2))) {
        bytes.add(int.parse(input.substring(i + 1, i + 3), radix: 16));
        i += 3;
      }
      out.write(utf8.decode(bytes, allowMalformed: true));
    } else {
      out.write(input[i]);
      i++;
    }
  }
  return out.toString();
}

bool _isHexDigit(int codeUnit) =>
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    (codeUnit >= 0x41 && codeUnit <= 0x46) ||
    (codeUnit >= 0x61 && codeUnit <= 0x66);

String _audioName(String dictId, String resourceName) {
  final slash = resourceName.lastIndexOf('/');
  final dot = resourceName.lastIndexOf('.');
  var extension = dot > slash ? resourceName.substring(dot).toLowerCase() : '';
  if (!_audioExtension.hasMatch(extension)) extension = '.bin';
  final digest = sha1.convert(utf8.encode('$dictId:$resourceName')).toString();
  final prefix = dictId.length > 6 ? dictId.substring(0, 6) : dictId;
  return '${prefix}_${digest.substring(0, 10)}$extension'.replaceAll('-', '_');
}

Future<Uint8List?> _findAudio(
  Dictionary dictionary,
  String name,
  _MdictCache mdxCache,
) async {
  for (final mddPath in dictionary.mddPaths) {
    if (mddPath.isEmpty) continue;
    try {
      final reader = await mdxCache.openMdd(mddPath);
      if (reader == null) continue;
      final data = reader.getResource(name);
      if (data != null && data.isNotEmpty) return data;
    } catch (_) {
      continue;
    }
  }
  return _readContainedFile(dictionary.dir, name);
}

/// Read `dir/name` only when the resolved path stays inside [dir].
Future<Uint8List?> _readContainedFile(String dir, String name) async {
  if (dir.isEmpty || name.isEmpty) return null;
  try {
    final base = Directory(dir).resolveSymbolicLinksSync();
    final parts = name
        .split('/')
        .where((part) => part.isNotEmpty && part != '.')
        .toList(growable: false);
    if (parts.isEmpty) return null;
    final candidate = parts.fold<String>(
      base,
      (path, part) => '$path${Platform.pathSeparator}$part',
    );
    final file = File(candidate);
    if (!file.existsSync()) return null;
    final resolved = file.resolveSymbolicLinksSync();
    final baseCompare = Platform.isWindows ? base.toLowerCase() : base;
    final targetCompare = Platform.isWindows
        ? resolved.toLowerCase()
        : resolved;
    final prefix = baseCompare.endsWith(Platform.pathSeparator)
        ? baseCompare
        : '$baseCompare${Platform.pathSeparator}';
    if (!targetCompare.startsWith(prefix)) return null;
    return await file.readAsBytes();
  } on FileSystemException {
    return null;
  }
}

String _readme(int notes, int audio) =>
    'Touitsu Anki export\n'
    '1. Import anki.csv as a custom note type (Word, Reading, Definition, Dictionary, Tags, Audio).\n'
    '2. Put files from media/ into your Anki collection.media folder (or import them with a deck).\n'
    '3. The Audio field uses [sound:filename] syntax.\n'
    'Notes: $notes; audio files: $audio\n';

String _timestamp(DateTime now) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${now.year.toString().padLeft(4, '0')}${two(now.month)}${two(now.day)}'
      '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
}

class _MdictCache {
  final Map<String, MdictReader?> _mdx = {};
  final Map<String, MdictReader?> _mdd = {};

  Future<MdictReader?> openMdx(String path) async {
    if (_mdx.containsKey(path)) return _mdx[path];
    MdictReader? reader;
    if (path.isNotEmpty && File(path).existsSync()) {
      final candidate = MdictReader(path);
      try {
        await candidate.open(readKeys: false);
        reader = candidate;
      } catch (_) {
        reader = null;
      }
    }
    _mdx[path] = reader;
    return reader;
  }

  Future<MdictReader?> openMdd(String path) async {
    if (_mdd.containsKey(path)) return _mdd[path];
    MdictReader? reader;
    if (path.isNotEmpty && File(path).existsSync()) {
      final candidate = MdictReader(path);
      try {
        // Resource lookup needs the parsed key/resource list.
        await candidate.open();
        reader = candidate;
      } catch (_) {
        reader = null;
      }
    }
    _mdd[path] = reader;
    return reader;
  }

  Future<void> close() async {
    for (final reader in _mdx.values) {
      await reader?.close();
    }
    for (final reader in _mdd.values) {
      await reader?.close();
    }
    _mdx.clear();
    _mdd.clear();
  }
}

class _IndexCache {
  final Map<String, KeyIndexReader?> _readers = {};

  KeyIndexReader? open(String path) {
    if (_readers.containsKey(path)) return _readers[path];
    KeyIndexReader? reader;
    if (File(path).existsSync()) {
      try {
        reader = KeyIndexReader.open(path);
      } on SqliteException {
        reader = null;
      }
    }
    _readers[path] = reader;
    return reader;
  }

  void close() {
    for (final reader in _readers.values) {
      reader?.close();
    }
    _readers.clear();
  }
}

class _ReadingsCache {
  final Map<String, Database?> _databases = {};
  final Map<String, bool> _hasReadings = {};

  Database? open(String path) {
    if (_databases.containsKey(path)) return _databases[path];
    Database? db;
    if (File(path).existsSync()) {
      try {
        db = sqlite3.open(path, mode: OpenMode.readOnly);
      } on SqliteException {
        db = null;
      }
    }
    _databases[path] = db;
    return db;
  }

  bool hasReadings(String path, Database db) {
    final cached = _hasReadings[path];
    if (cached != null) return cached;
    var has = false;
    try {
      has = db
          .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='readings'",
          )
          .isNotEmpty;
    } on SqliteException {
      has = false;
    }
    _hasReadings[path] = has;
    return has;
  }

  void close() {
    for (final db in _databases.values) {
      db?.close();
    }
    _databases.clear();
    _hasReadings.clear();
  }
}
