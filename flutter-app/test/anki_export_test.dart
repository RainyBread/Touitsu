import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/export/anki_export.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/japanese/normalize.dart';
import 'package:touitsu/core/models/dictionary.dart';

const _vvDir = 'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕';
const _vvMdx = '$_vvDir/vvlexicon.mdx';
const _vvMdd = '$_vvDir/vvlexicon.mdd';

/// Mirrors the desktop `_IS_KANA_RE`.
final RegExp _isKana = RegExp(r'^[぀-ヿー・〜～\s]+$');

Dictionary _vvDictionary() => Dictionary(
  id: 'vv0001',
  name: '複合動詞レキシコン',
  dir: _vvDir,
  mdxPath: _vvMdx,
  mddPaths: File(_vvMdd).existsSync() ? const [_vvMdd] : const [],
  cssPaths: const [],
  tags: const ['ja_ja', 'study'],
  groups: const [],
  enabled: true,
  userModified: false,
  priority: 0,
  allowScripts: null,
  available: true,
);

Future<Directory> _tempDir() async {
  final temp = await Directory.systemTemp.createTemp('touitsu_anki_');
  addTearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });
  return temp;
}

/// Build the real dictionary's key index where [exportAnki] expects it and
/// return a few distinct keys.
Future<List<String>> _buildIndex(Directory temp) async {
  final dbPath = keyIndexPath(temp.path, _vvMdx);
  await buildKeyIndex(mdxPath: _vvMdx, dbPath: dbPath);
  final index = KeyIndexReader.open(dbPath);
  try {
    return index.prefixKeys('', limit: 5);
  } finally {
    index.close();
  }
}

/// Small RFC 4180 reader used to verify the writer's quoting.
List<List<String>> _parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  void endField() {
    row.add(field.toString());
    field.clear();
  }

  while (i < text.length) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
        i++;
        continue;
      }
      field.write(ch);
      i++;
      continue;
    }
    if (ch == '"' && field.isEmpty) {
      inQuotes = true;
      i++;
      continue;
    }
    if (ch == ',') {
      endField();
      i++;
      continue;
    }
    if (ch == '\n') {
      endField();
      rows.add(row);
      row = <String>[];
      i++;
      continue;
    }
    if (ch == '\r') {
      i++;
      continue;
    }
    field.write(ch);
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    endField();
    rows.add(row);
  }
  return rows;
}

void main() {
  test('exports a BOM CSV with resolved rows', () async {
    if (!File(_vvMdx).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final temp = await _tempDir();
    final keys = await _buildIndex(temp);
    expect(keys, isNotEmpty);
    final dictionary = _vvDictionary();
    final selected = keys.take(2).toList();

    final result = await exportAnki(
      items: [for (final key in selected) AnkiExportItem(dictionary.id, key)],
      dictionaries: [dictionary],
      indexDir: temp.path,
      includeAudio: false,
    );

    expect(result.bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    expect(
      result.filename,
      matches(RegExp(r'^touitsu-anki-\d{8}-\d{6}\.csv$')),
    );
    expect(result.mimeType, 'text/csv; charset=utf-8');
    expect(result.notes, 2);
    expect(result.audio, 0);
    expect(result.missing, isEmpty);

    final text = utf8.decode(result.bytes);
    expect(
      text.startsWith('Word,Reading,Definition,Dictionary,Tags,Audio\n'),
      isTrue,
    );
    expect(text.contains('\r'), isFalse);

    final rows = _parseCsv(text);
    expect(rows, hasLength(3));
    expect(rows.first, [
      'Word',
      'Reading',
      'Definition',
      'Dictionary',
      'Tags',
      'Audio',
    ]);
    for (var i = 0; i < selected.length; i++) {
      final row = rows[i + 1];
      expect(row, hasLength(6));
      expect(row[0], selected[i]);
      expect(row[2].trim(), isNotEmpty);
      expect(row[3], dictionary.name);
      expect(row[4], 'ja_ja study');
      expect(row[5], '');
      final expectedReading = _isKana.hasMatch(selected[i])
          ? katakanaToHiragana(selected[i])
          : '';
      // The test index has no readings table, so kanji keys read as ''.
      expect(row[1], expectedReading);
    }
  });

  test('CSV writer quotes commas, quotes and newlines', () {
    final bytes = buildAnkiCsv([
      [
        'word',
        'reading',
        'a, b "quoted"\nsecond line',
        'dictionary',
        'tag one',
        '',
      ],
    ]);

    expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    final text = utf8.decode(bytes);
    expect(
      text.startsWith('Word,Reading,Definition,Dictionary,Tags,Audio\n'),
      isTrue,
    );
    expect(text.contains('"a, b ""quoted""\nsecond line"'), isTrue);
    expect(text.contains('\r'), isFalse);

    final rows = _parseCsv(text);
    expect(rows, hasLength(2));
    expect(rows[1][2], 'a, b "quoted"\nsecond line');
    expect(rows[1][5], '');
  });

  test('audio export returns a ZIP with anki.csv and README.txt', () async {
    if (!File(_vvMdx).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final temp = await _tempDir();
    final keys = await _buildIndex(temp);
    expect(keys, isNotEmpty);
    final dictionary = _vvDictionary();

    final result = await exportAnki(
      items: [AnkiExportItem(dictionary.id, keys.first)],
      dictionaries: [dictionary],
      indexDir: temp.path,
      includeAudio: true,
    );

    expect(
      result.filename,
      matches(RegExp(r'^touitsu-anki-\d{8}-\d{6}\.zip$')),
    );
    expect(result.mimeType, 'application/zip');
    expect(result.notes, 1);

    final archive = ZipDecoder().decodeBytes(result.bytes);
    final csvFile = archive.findFile('anki.csv');
    final readme = archive.findFile('README.txt');
    expect(csvFile, isNotNull);
    expect(readme, isNotNull);
    final csv = utf8.decode(csvFile!.content);
    expect(
      csv.startsWith('Word,Reading,Definition,Dictionary,Tags,Audio\n'),
      isTrue,
    );
    final mediaFiles = archive.files.where(
      (f) => f.isFile && f.name.startsWith('media/'),
    );
    expect(mediaFiles, hasLength(result.audio));
    expect(
      utf8.decode(readme!.content),
      contains('Notes: 1; audio files: ${result.audio}'),
    );
  });

  test('rejects empty selections and dedupes identical items', () async {
    final temp = await _tempDir();
    await expectLater(
      exportAnki(
        items: const [],
        dictionaries: const [],
        indexDir: temp.path,
        includeAudio: false,
      ),
      throwsArgumentError,
    );

    final result = await exportAnki(
      items: const [
        AnkiExportItem('absent', 'same'),
        AnkiExportItem('absent', 'same'),
        AnkiExportItem('', 'invalid'),
        AnkiExportItem('absent', '   '),
      ],
      dictionaries: const [],
      indexDir: temp.path,
      includeAudio: false,
    );
    expect(result.notes, 0);
    expect(result.audio, 0);
    expect(result.missing, ['absent:same']);
    expect(result.bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
  });

  test('caps the selection at 500 unique items', () async {
    final temp = await _tempDir();
    final unique = [
      for (var i = 0; i < 501; i++) AnkiExportItem('absent', 'key$i'),
    ];
    await expectLater(
      exportAnki(
        items: unique,
        dictionaries: const [],
        indexDir: temp.path,
        includeAudio: false,
      ),
      throwsArgumentError,
    );

    final duplicated = [
      for (var i = 0; i < 501; i++) AnkiExportItem('absent', 'key${i % 250}'),
    ];
    final result = await exportAnki(
      items: duplicated,
      dictionaries: const [],
      indexDir: temp.path,
      includeAudio: false,
    );
    expect(result.missing, hasLength(250));
    expect(result.notes, 0);
  });
}
