import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:touitsu/core/index/coverage_index.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/japanese/normalize.dart';
import 'package:touitsu/core/models/dictionary.dart';

const _vv =
    'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_coverage_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('builds coverage and preserves corpus rows', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final sep = Platform.pathSeparator;
    final dataDir = '${temp.path}${sep}data';
    final indexDir = '${temp.path}${sep}index';
    final dictionary = Dictionary(
      id: 'vvlexicon',
      name: '複合動詞レキシコン',
      dir: File(_vv).parent.path,
      mdxPath: _vv,
      mddPaths: const [],
      cssPaths: const [],
      tags: const ['verb'],
      groups: const [],
      enabled: true,
      userModified: false,
      priority: 0,
      allowScripts: null,
      available: true,
    );
    await ensureKeyIndex(mdxPath: _vv, indexDir: indexDir);

    var progressCalls = 0;
    final built = await rebuildCoverage(
      dataDir: dataDir,
      dictionaries: [dictionary],
      indexDir: indexDir,
      onProgress: (done, total) {
        progressCalls++;
        expect(done, lessThanOrEqualTo(total));
      },
    );
    expect(built.dictsUsed, 1);
    expect(built.words, greaterThan(0));
    expect(progressCalls, greaterThan(0));

    final reader = KeyIndexReader.open(keyIndexPath(indexDir, _vv));
    late final String sampleKey;
    try {
      sampleKey = reader
          .prefixKeys('', limit: 50)
          .firstWhere((key) => normKey(key).isNotEmpty);
    } finally {
      reader.close();
    }
    final coverage = coverageFor(dataDir: dataDir, words: [sampleKey]);
    expect(coverage[normKey(sampleKey)], 1);

    // A second dictionary sharing the same headword must increment, not
    // replace, the count in the streamed SQLite aggregation.
    final two = await rebuildCoverage(
      dataDir: dataDir,
      dictionaries: [
        dictionary,
        dictionary.copyWith(id: 'vvlexicon-2'),
      ],
      indexDir: indexDir,
    );
    expect(two.words, built.words);
    expect(
      coverageFor(dataDir: dataDir, words: [sampleKey])[normKey(sampleKey)],
      2,
    );

    // A corpus imported by another feature survives a coverage rebuild.
    final dbPath = coverageDbPath(dataDir);
    var db = sqlite3.open(dbPath);
    db.execute("INSERT OR REPLACE INTO corpus VALUES ('テスト', 42, 7, 'unit')");
    db.close();

    final rebuilt = await rebuildCoverage(
      dataDir: dataDir,
      dictionaries: const <Dictionary>[],
      indexDir: indexDir,
    );
    expect(rebuilt.dictsUsed, 0);
    expect(rebuilt.words, 0);

    db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    try {
      final corpus = db.select(
        "SELECT count, rank, source FROM corpus WHERE word_norm = 'テスト'",
      );
      expect(corpus, hasLength(1));
      expect(corpus.first['count'], 42);
      expect(corpus.first['rank'], 7);
      expect(corpus.first['source'], 'unit');
      final meta = <String, String>{
        for (final row in db.select('SELECT k, v FROM meta'))
          row['k'] as String: row['v'] as String,
      };
      expect(meta['built_at'], isNotNull);
      expect(meta['total_dicts'], '0');
      expect(meta['words'], '0');
    } finally {
      db.close();
    }
  });

  test('coverageFor treats a missing database as zero coverage', () {
    final missing = '${temp.path}${Platform.pathSeparator}no-data';
    expect(coverageFor(dataDir: missing, words: const ['テスト']), isEmpty);
  });
}
