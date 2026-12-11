import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/catalog/catalog_repository.dart';
import 'package:touitsu/core/catalog/tags.dart';

void main() {
  late Directory temp;
  late String root;
  late String dbPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_catalog_');
    root = '${temp.path}/mdicts';
    await Directory('$root/Shinmeikai').create(recursive: true);
    await File('$root/Shinmeikai/新明解国語辞典.mdx').writeAsBytes(const []);
    await File('$root/Shinmeikai/新明解国語辞典.mdd').writeAsBytes(const []);
    await File('$root/Shinmeikai/新明解国語辞典.css').writeAsString('body{}');
    await Directory('$root/RiHan').create(recursive: true);
    await File('$root/RiHan/日汉双解词典.mdx').writeAsBytes(const []);
    dbPath = '${temp.path}/catalog.db';
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('tag inference follows the desktop order', () {
    expect(inferTags('新明解国語辞典'), ['ja_ja']);
    expect(inferTags('日汉双解词典'), ['dual', 'ja_zh']);
    expect(inferTags('類語辞典'), ['thesaurus']);
    expect(inferTags('完全不相关'), ['other']);
  });

  test('custom tags keep their own label instead of collapsing to 未分类', () {
    expect(displayFor('ja_ja').label, '日日');
    expect(displayFor('我的标签').label, '我的标签');
    expect(displayFor('我的标签').order, 500);
    expect(displayFor('').label, '未分类');
  });

  test('scan preview, import, toggle, priority, delete, restore', () {
    final catalog = CatalogRepository.open(dbPath);
    try {
      final preview = catalog.scanFolder(root);
      expect(preview.items.length, 2);
      expect(preview.items.first.conflict, isNull);
      final first = preview.items
          .firstWhere((item) => item.dictionary.name == '新明解国語辞典')
          .dictionary;
      expect(first.mddPaths, hasLength(1));
      expect(first.cssPaths, hasLength(1));
      expect(first.tags, ['ja_ja']);

      final summary = catalog.importItems([
        for (final item in preview.items) item.dictionary,
      ]);
      expect(summary.imported, 2);
      expect(catalog.list(), hasLength(2));
      final imported = catalog.list();
      final id = imported.first.id;

      catalog.batchToggle([id], false);
      expect(catalog.get(id)!.enabled, isFalse);
      expect(catalog.get(id)!.userModified, isTrue);

      catalog.updateDictionary(id, tags: ['grammar'], groups: ['custom']);
      expect(catalog.get(id)!.tags, ['grammar']);

      catalog.setPriority(imported.reversed.map((d) => d.id).toList());
      expect(catalog.list().first.id, imported.last.id);

      catalog.deleteDictionaries([id]);
      expect(catalog.list(), hasLength(1));
      expect(catalog.listRemoved().any((item) => item.id == id), isTrue);

      catalog.restoreDictionaries([id]);
      expect(catalog.get(id), isNotNull);
      expect(catalog.listRemoved().any((item) => item.id == id), isFalse);
    } finally {
      catalog.close();
    }
  });

  test('source-root scan registers and preserves user edits', () {
    final catalog = CatalogRepository.open(dbPath);
    try {
      final list = catalog.scanSourceRoots([root]);
      expect(list, hasLength(2));
      final id = list.first.id;
      expect(list.first.groups, ['mdicts']);
      catalog.updateDictionary(id, enabled: false, tags: ['pitch']);
      final again = catalog.scanSourceRoots([root]);
      final updated = again.firstWhere((d) => d.id == id);
      expect(updated.enabled, isFalse);
      expect(updated.tags, ['pitch']);
    } finally {
      catalog.close();
    }
  });

  test('duplicate import is skipped unless overwrite', () {
    final catalog = CatalogRepository.open(dbPath);
    try {
      final preview = catalog.scanFolder(root);
      catalog.importItems([for (final item in preview.items) item.dictionary]);
      final again = catalog.scanFolder(root);
      expect(again.items.every((item) => item.conflict == 'duplicate'), isTrue);
      final skipped = catalog.importItems([
        for (final item in again.items) item.dictionary,
      ]);
      expect(skipped.imported, 0);
      expect(skipped.skipped, 2);
      final overwritten = catalog.importItems([
        for (final item in again.items) item.dictionary,
      ], conflict: 'overwrite');
      expect(overwritten.overwritten, 2);
    } finally {
      catalog.close();
    }
  });
}
