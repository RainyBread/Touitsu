import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/mdict/mdict_reader.dart';

const _vv =
    'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';
const _nhk =
    'E:/MyStorage/JapaneseDicts/mdicts/NHK日本語発音アクセント辞書/NHK日本語発音アクセント辞書.mdx';

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_index_');
  });
  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('builds/queries a plain v2 index and reads by span', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final db = '${temp.path}/vv.keys.db';
    var progressCalls = 0;
    await buildKeyIndex(
      mdxPath: _vv,
      dbPath: db,
      onProgress: (_) => progressCalls++,
    );
    expect(progressCalls, greaterThan(0));
    expect(indexIsCurrent(db, _vv), isTrue);
    final reader = KeyIndexReader.open(db);
    try {
      expect(reader.countKeys(), 22715);
      final sample = reader.prefixKeys('', limit: 5);
      expect(sample, isNotEmpty);
      final key = sample.first;
      expect(reader.exactKeys(key), contains(key));
      final suffix = key.substring(key.length > 2 ? key.length - 2 : 0);
      expect(reader.suffixKeys(suffix, limit: 50), contains(key));
      final spans = reader.spansForKey(key);
      expect(spans, isNotEmpty);
      final runtime = MdictReader(_vv);
      await runtime.open(readKeys: false);
      try {
        final decoded = runtime.header.encoding.decode(
          runtime.readRecord(spans.first.recordStart, spans.first.recordEnd),
        );
        expect(decoded, isNotEmpty);
      } finally {
        await runtime.close();
      }
    } finally {
      reader.close();
    }
  });

  test('builds an index for an Encrypted=2 dictionary', () async {
    if (!File(_nhk).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final db = '${temp.path}/nhk.keys.db';
    await buildKeyIndex(mdxPath: _nhk, dbPath: db);
    final reader = KeyIndexReader.open(db);
    try {
      expect(reader.countKeys(), 281729);
      final sample = reader.prefixKeys('', limit: 3);
      expect(sample, isNotEmpty);
      expect(reader.exactKeys(sample.first), contains(sample.first));
    } finally {
      reader.close();
    }
  });
}
