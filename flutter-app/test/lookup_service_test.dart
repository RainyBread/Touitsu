import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/models/dictionary.dart';
import 'package:touitsu/core/models/search_models.dart';
import 'package:touitsu/core/search/lookup_service.dart';

const _vv =
    'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';

void main() {
  late Directory temp;
  late Dictionary dictionary;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_lookup_');
    dictionary = Dictionary(
      id: dictIdFor(_vv),
      name: 'vvlexicon',
      dir: File(_vv).parent.path,
      mdxPath: _vv,
      mddPaths: const [],
      cssPaths: const [],
      tags: const ['grammar'],
      groups: const ['mdicts'],
      enabled: true,
      userModified: false,
      priority: 0,
      allowScripts: null,
      available: true,
    );
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('exact/prefix/suffix/suggest/peek on a real index', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final db = keyIndexPath(temp.path, _vv);
    await buildKeyIndex(mdxPath: _vv, dbPath: db);
    final index = KeyIndexReader.open(db);
    final sample = index.prefixKeys('', limit: 1).first;
    index.close();

    final service = LookupService(indexDir: temp.path);
    try {
      final exact = await service.lookup(
        query: sample,
        dictionaries: [dictionary],
      );
      expect(exact.results, isNotEmpty, reason: 'exact $sample');
      expect(exact.results.first.key, sample);
      expect(exact.results.first.snippet, isNotEmpty);
      expect(exact.missingIndex, isEmpty);

      final prefix = await service.lookup(
        query: sample.substring(0, 1),
        dictionaries: [dictionary],
        mode: SearchMode.prefix,
      );
      expect(prefix.results, isNotEmpty);

      final suffix = await service.lookup(
        query: sample.substring(sample.length - 1),
        dictionaries: [dictionary],
        mode: SearchMode.suffix,
      );
      expect(suffix.results, isNotEmpty);

      final suggestions = await service.suggest(
        query: sample,
        dictionaries: [dictionary],
      );
      expect(suggestions, isNotEmpty);
      expect(suggestions.first.kind, SuggestKind.exact);
      expect(suggestions.first.dictCount, 1);

      final peek = await service.peek(
        query: sample,
        dictionaries: [dictionary],
      );
      expect(peek.found, isTrue);
      expect(peek.snippet, isNotEmpty);
      expect(peek.results, isNotEmpty);
    } finally {
      await service.dispose();
    }
  });

  test('@@@LINK aliases are resolved, not shown raw', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final db = keyIndexPath(temp.path, _vv);
    await buildKeyIndex(mdxPath: _vv, dbPath: db);
    final service = LookupService(indexDir: temp.path);
    try {
      final payloads = await service.payloadsFor(dictionary, 'のっとる');
      expect(payloads, isNotEmpty);
      expect(payloads.first.trim(), isNot(startsWith('@@@LINK=')));
      expect(payloads.first, contains('乗っ取る'));
    } finally {
      await service.dispose();
    }
  });

  test('missing index is reported instead of throwing', () async {
    final service = LookupService(indexDir: temp.path);
    try {
      final response = await service.lookup(
        query: '猫',
        dictionaries: [dictionary],
      );
      expect(response.results, isEmpty);
      expect(response.missingIndex, hasLength(1));
      expect(response.missingIndex.first.dictId, dictionary.id);
    } finally {
      await service.dispose();
    }
  });

  test(
    'reader cache grows with the enabled dictionary count (no LRU thrash)',
    () {
      final service = LookupService(indexDir: temp.path);
      expect(service.readerCacheCapacity, 40);
      service.ensureReaderCacheCapacity(52);
      expect(service.readerCacheCapacity, 60);
      service.ensureReaderCacheCapacity(5);
      expect(service.readerCacheCapacity, 60, reason: 'capacity never shrinks');
    },
  );
}
