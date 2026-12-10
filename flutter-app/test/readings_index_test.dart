import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/models/morpheme.dart';
import 'package:touitsu/core/readings/readings_index.dart';
import 'package:touitsu/core/unidic/kanji.dart';
import 'package:touitsu/core/unidic/tokenizer.dart';

const _vv =
    'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';

class FakeTokenizer implements Tokenizer {
  int calls = 0;

  @override
  List<Morpheme> tokenize(String text) => const [];

  @override
  String? readingFor(String word) {
    calls++;
    return 'ねこ';
  }

  @override
  List<String> shortUnits(String text) => const [];

  @override
  List<String> lemmas(String word) => const [];
}

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_readings_');
  });
  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('builds readings incrementally and uses the shared cache', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final db = keyIndexPath(temp.path, _vv);
    await buildKeyIndex(mdxPath: _vv, dbPath: db);
    final cache = '${temp.path}/readings_cache.db';

    final first = FakeTokenizer();
    final result = await buildReadingsIndex(
      mdxPath: _vv,
      indexDir: temp.path,
      tokenizer: first,
      cacheDbPath: cache,
    );
    expect(result.added, greaterThan(0));
    expect(first.calls, greaterThan(0));

    final reader = KeyIndexReader.open(db);
    try {
      expect(reader.hasReadings(), isTrue);
      final matches = reader.readingMatches('ねこ');
      expect(matches, isNotEmpty);
      expect(hasKanji(matches.first), isTrue);
      expect(reader.readingPrefixMatches('ね'), isNotEmpty);
    } finally {
      reader.close();
    }

    // Incremental: existing readings are skipped without tokenizing.
    final second = FakeTokenizer();
    final again = await buildReadingsIndex(
      mdxPath: _vv,
      indexDir: temp.path,
      tokenizer: second,
      cacheDbPath: cache,
    );
    expect(again.added, 0);
    expect(second.calls, 0);

    // Clear rows; the shared cache must satisfy every lookup.
    final con = sqlite3.open(db);
    con.execute('DELETE FROM readings');
    con.close();
    final third = FakeTokenizer();
    final fromCache = await buildReadingsIndex(
      mdxPath: _vv,
      indexDir: temp.path,
      tokenizer: third,
      cacheDbPath: cache,
    );
    expect(fromCache.added, greaterThan(0));
    expect(third.calls, 0);
  });
}
