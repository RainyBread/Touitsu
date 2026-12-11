import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/index/content_index.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/mdict/mdict_reader.dart';
import 'package:touitsu/core/text/html_text.dart';

const _vv =
    'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_content_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('builds, reports status and searches content', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final sep = Platform.pathSeparator;
    final indexDir = '${temp.path}${sep}index';
    await ensureKeyIndex(mdxPath: _vv, indexDir: indexDir);

    var progressCalls = 0;
    final built = await buildContentIndex(
      mdxPath: _vv,
      indexDir: indexDir,
      onProgress: (done, total) {
        progressCalls++;
        expect(done, lessThanOrEqualTo(total));
      },
    );
    expect(built.skipped, isFalse);
    expect(built.entries, greaterThan(0));
    expect(progressCalls, greaterThan(0));

    final status = contentStatus(mdxPath: _vv, indexDir: indexDir);
    expect(status.indexed, isTrue);
    expect(status.current, isTrue);
    expect(status.stale, isFalse);
    expect(status.entries, built.entries);
    expect(status.error, isNull);

    final sample = await _sampleTerm();
    expect(sample, isNotNull, reason: 'no entry with a text run');
    final term = sample!.$2;
    final shortTerm = sample.$3;

    final long = await searchContentIndex(
      mdxPath: _vv,
      indexDir: indexDir,
      query: term,
    );
    expect(long.query, term);
    expect(long.shortQuery, isFalse);
    expect(long.items, isNotEmpty);
    expect(long.items.first.snippet, contains('<mark>'));
    expect(long.totalIndexed, built.entries);

    final short = await searchContentIndex(
      mdxPath: _vv,
      indexDir: indexDir,
      query: shortTerm,
      limit: 5,
    );
    expect(short.shortQuery, isTrue);
    expect(short.items, isNotEmpty);
    expect(short.items.first.snippet, contains('<mark>'));
    expect(short.totalIndexed, built.entries);

    // A current index is reused unless force is set.
    final again = await buildContentIndex(mdxPath: _vv, indexDir: indexDir);
    expect(again.skipped, isTrue);
    expect(again.entries, built.entries);

    // Cancelling a forced rebuild removes the temp DB and keeps the old index.
    var checks = 0;
    await expectLater(
      buildContentIndex(
        mdxPath: _vv,
        indexDir: indexDir,
        force: true,
        checkCancelled: () {
          checks++;
          if (checks > 20) throw StateError('cancelled');
        },
      ),
      throwsA(isA<StateError>()),
    );
    final afterCancel = contentStatus(mdxPath: _vv, indexDir: indexDir);
    expect(afterCancel.current, isTrue);
    expect(afterCancel.entries, built.entries);
    final leftovers = Directory(indexDir)
        .listSync()
        .where((entity) => entity.path.endsWith('.tmp'));
    expect(leftovers, isEmpty);

    // Searching without a current index throws.
    final missingDir = '${temp.path}${sep}missing';
    await expectLater(
      searchContentIndex(
        mdxPath: _vv,
        indexDir: missingDir,
        query: 'テスト',
      ),
      throwsA(isA<ContentIndexMissing>()),
    );
  });
}

/// Sample an indexed entry and return (key, >=3-char term, 1-char term) taken
/// from its text body.
Future<(String, String, String)?> _sampleTerm() async {
  final reader = MdictReader(_vv);
  await reader.open();
  try {
    final seen = <String>{};
    for (final span in reader.keySpans) {
      if (!seen.add(span.key)) continue;
      final payloads = reader.getHtml(span.key);
      if (payloads.isEmpty) continue;
      if (payloads.first.trimLeft().startsWith('@@@LINK=')) continue;
      final text = htmlToText(payloads.join('<hr>'));
      final match = RegExp(
        r'[\u3040-\u30ff\u4e00-\u9fff]{3,}',
      ).firstMatch(text);
      if (match == null) continue;
      final run = match.group(0)!;
      return (span.key, run.substring(0, 3), run.substring(0, 1));
    }
    return null;
  } finally {
    await reader.close();
  }
}
