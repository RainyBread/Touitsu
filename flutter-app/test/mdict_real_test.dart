import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/mdict/mdict_reader.dart';

const _vv = 'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';
const _vvMdd = 'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdd';
const _nhk =
    'E:/MyStorage/JapaneseDicts/mdicts/NHK日本語発音アクセント辞書/NHK日本語発音アクセント辞書.mdx';

void main() {
  test('reads a small plain v2 MDX', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final reader = MdictReader(_vv);
    await reader.open();
    try {
      expect(reader.keySpans.length, 22715);
      final first = reader.keySpans.first;
      final html = reader.getHtml(first.key);
      expect(html, isNotEmpty);
      expect(html.first.length, greaterThan(0));
      // Runtime (index-style) reads must match key-list reads.
      final raw = reader.readRecord(first.recordStart, first.recordEnd);
      expect(reader.header.encoding.decode(raw), contains(html.first));
    } finally {
      await reader.close();
    }
  });

  test('reads an Encrypted=2 v2 MDX', () async {
    if (!File(_nhk).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final reader = MdictReader(_nhk);
    await reader.open();
    try {
      expect(reader.header.hasEncryptedKeyInfo, isTrue);
      expect(reader.keySpans.length, 281729);
      final sample = reader.keySpans[1000];
      expect(reader.getHtml(sample.key), isNotEmpty);
    } finally {
      await reader.close();
    }
  });

  test('runtime open does not need the key list', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final withKeys = MdictReader(_vv);
    await withKeys.open();
    final span = withKeys.keySpans[500];
    final expected = withKeys.getHtml(span.key).first;
    await withKeys.close();

    final runtime = MdictReader(_vv);
    await runtime.open(readKeys: false);
    try {
      final bytes = runtime.readRecord(span.recordStart, span.recordEnd);
      expect(runtime.header.encoding.decode(bytes), contains(expected));
    } finally {
      await runtime.close();
    }
  });

  test('reads an MDD resource', () async {
    if (!File(_vvMdd).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final reader = MdictReader(_vvMdd);
    await reader.open();
    try {
      expect(reader.isMdd, isTrue);
      expect(reader.keySpans, isNotEmpty);
      final key = reader.keySpans.first.key;
      final data = reader.getResource(key);
      expect(data, isNotNull);
      expect(data!.length, greaterThan(0));
    } finally {
      await reader.close();
    }
  });
}
