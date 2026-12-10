import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../index/key_index.dart';
import '../models/dictionary.dart';
import 'tags.dart';

class ScanItem {
  const ScanItem({
    required this.dictionary,
    required this.conflict,
    required this.ignored,
  });

  final Dictionary dictionary;

  /// `duplicate`, `name_clash`, `ignored`, or null.
  final String? conflict;
  final bool ignored;
}

class ScanResult {
  const ScanResult({required this.folder, required this.items});
  final String folder;
  final List<ScanItem> items;
}

class ImportSummary {
  const ImportSummary({
    required this.imported,
    required this.skipped,
    required this.overwritten,
    required this.ids,
    required this.errors,
  });

  final int imported;
  final int skipped;
  final int overwritten;
  final List<String> ids;
  final List<String> errors;
}

class RemovedDictionary {
  const RemovedDictionary({
    required this.id,
    required this.name,
    required this.mdxPath,
    required this.deletedAt,
    required this.archived,
  });

  final String id;
  final String name;
  final String mdxPath;
  final String deletedAt;
  final bool archived;
}

class CatalogRepository {
  CatalogRepository._(this.path, this._db);

  final String path;
  final Database _db;

  static CatalogRepository open(String path) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    _ensureSchema(db);
    return CatalogRepository._(path, db);
  }

  void close() => _db.close();

  static void _ensureSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS dicts(
        id TEXT PRIMARY KEY,
        name TEXT,
        dir TEXT,
        mdx_path TEXT,
        mdd_path TEXT,
        css_path TEXT,
        tags TEXT,
        groups TEXT,
        enabled INTEGER DEFAULT 1,
        user_modified INTEGER DEFAULT 0,
        priority INTEGER DEFAULT 0,
        css_paths TEXT,
        mdd_paths TEXT,
        allow_scripts INTEGER,
        origin TEXT DEFAULT 'direct',
        source_uri TEXT
      )
    ''');
    _ensureColumn(db, 'dicts', 'priority', 'INTEGER DEFAULT 0');
    _ensureColumn(db, 'dicts', 'css_paths', 'TEXT');
    _ensureColumn(db, 'dicts', 'mdd_paths', 'TEXT');
    _ensureColumn(db, 'dicts', 'allow_scripts', 'INTEGER');
    _ensureColumn(db, 'dicts', 'origin', "TEXT DEFAULT 'direct'");
    _ensureColumn(db, 'dicts', 'source_uri', 'TEXT');
    db.execute('''
      CREATE TABLE IF NOT EXISTS dicts_archive(
        id TEXT PRIMARY KEY, name TEXT, dir TEXT, mdx_path TEXT,
        mdd_path TEXT, css_path TEXT, tags TEXT, groups TEXT,
        enabled INTEGER, user_modified INTEGER, priority INTEGER,
        css_paths TEXT, mdd_paths TEXT, allow_scripts INTEGER,
        origin TEXT, source_uri TEXT, deleted_at TEXT
      )
    ''');
    _ensureColumn(db, 'dicts_archive', 'origin', 'TEXT');
    _ensureColumn(db, 'dicts_archive', 'source_uri', 'TEXT');
    db.execute('''
      CREATE TABLE IF NOT EXISTS dicts_ignored(
        id TEXT PRIMARY KEY, mdx_path TEXT, name TEXT, ignored_at TEXT
      )
    ''');
    db.execute(
      'CREATE TABLE IF NOT EXISTS catalog_meta(k TEXT PRIMARY KEY, v TEXT)',
    );
  }

  static void _ensureColumn(
    Database db,
    String table,
    String column,
    String decl,
  ) {
    final info = db.select('PRAGMA table_info($table)');
    if (!info.any((row) => row['name'] == column)) {
      db.execute('ALTER TABLE $table ADD COLUMN $column $decl');
    }
  }

  List<Dictionary> list() {
    final rows = _db.select('SELECT * FROM dicts ORDER BY priority, name');
    return [for (final row in rows) Dictionary.fromDbRow(row)];
  }

  List<Dictionary> listEnabledAvailable() => [
        for (final dictionary in list())
          if (dictionary.enabled && dictionary.available) dictionary,
      ];

  Dictionary? get(String id) {
    final rows = _db.select('SELECT * FROM dicts WHERE id = ?', [id]);
    return rows.isEmpty ? null : Dictionary.fromDbRow(rows.first);
  }

  Dictionary? byName(String name) {
    final rows = _db.select('SELECT * FROM dicts WHERE name = ? LIMIT 1', [name]);
    return rows.isEmpty ? null : Dictionary.fromDbRow(rows.first);
  }

  int _nextPriority() {
    final rows = _db.select('SELECT COALESCE(MAX(priority), 0) + 1 AS n FROM dicts');
    return (rows.first['n'] as int?) ?? 1;
  }

  void _insert(Dictionary dictionary) {
    final row = dictionary.toDbRow();
    final columns = row.keys.toList();
    final placeholders = List.filled(columns.length, '?').join(',');
    _db.execute(
      'INSERT INTO dicts(${columns.join(',')}) VALUES ($placeholders)',
      [for (final column in columns) row[column]],
    );
  }

  void _update(Dictionary dictionary) {
    final row = dictionary.toDbRow();
    final columns = row.keys.where((column) => column != 'id').toList();
    _db.execute(
      'UPDATE dicts SET ${columns.map((c) => '$c = ?').join(',')} WHERE id = ?',
      [...columns.map((column) => row[column]), dictionary.id],
    );
  }

  bool _isIgnored(String id, String mdxPath) {
    final rows = _db.select(
      'SELECT 1 FROM dicts_ignored WHERE id = ? OR mdx_path = ? LIMIT 1',
      [id, File(mdxPath).absolute.path],
    );
    return rows.isNotEmpty;
  }

  /// Recursively scan configured roots and register/update dictionaries.
  List<Dictionary> scanSourceRoots(List<String> roots) {
    for (final root in roots) {
      final directory = Directory(root);
      if (!directory.existsSync()) continue;
      final entries = <String>[];
      try {
        for (final entity in directory.listSync(recursive: true, followLinks: false)) {
          if (entity is File && entity.path.toLowerCase().endsWith('.mdx')) {
            entries.add(entity.path);
          }
        }
      } on FileSystemException {
        continue;
      }
      entries.sort();
      final groupName = p.basename(root);
      for (final mdxPath in entries) {
        final absolute = File(mdxPath).absolute.path;
        final id = dictIdFor(absolute);
        if (_isIgnored(id, absolute)) continue;
        final assets = discoverAssets(absolute);
        final name = p.basenameWithoutExtension(absolute);
        final existing = get(id);
        if (existing == null) {
          _insert(
            Dictionary(
              id: id,
              name: name,
              dir: p.dirname(absolute),
              mdxPath: absolute,
              mddPaths: assets.$2,
              cssPaths: assets.$1,
              tags: inferTags(name),
              groups: [groupName],
              enabled: true,
              userModified: false,
              priority: _nextPriority(),
              allowScripts: null,
              available: true,
            ),
          );
        } else {
          final keepUser = existing.userModified;
          _update(
            existing.copyWith(
              name: name,
              dir: p.dirname(absolute),
              mdxPath: absolute,
              mddPaths: assets.$2,
              cssPaths: assets.$1,
              tags: keepUser ? existing.tags : inferTags(name),
              groups: keepUser ? existing.groups : [groupName],
              enabled: keepUser ? existing.enabled : true,
              available: true,
            ),
          );
        }
      }
    }
    return list();
  }

  /// Preview a folder without touching the catalog.
  ScanResult scanFolder(String folder) {
    final directory = Directory(folder);
    if (!directory.existsSync()) {
      throw ArgumentError('目录不存在：$folder');
    }
    final files = <String>[];
    try {
      for (final entity in directory.listSync(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.mdx')) {
          files.add(entity.path);
        }
      }
    } on FileSystemException catch (error) {
      throw ArgumentError('无法读取目录：${error.message}');
    }
    files.sort();
    final items = <ScanItem>[];
    for (final mdxPath in files) {
      final absolute = File(mdxPath).absolute.path;
      final id = dictIdFor(absolute);
      final assets = discoverAssets(absolute);
      final name = p.basenameWithoutExtension(absolute);
      final dictionary = Dictionary(
        id: id,
        name: name,
        dir: p.dirname(absolute),
        mdxPath: absolute,
        mddPaths: assets.$2,
        cssPaths: assets.$1,
        tags: inferTags(name),
        groups: [p.basename(folder)],
        enabled: true,
        userModified: false,
        priority: 0,
        allowScripts: null,
        available: true,
      );
      final ignored = _isIgnored(id, absolute);
      String? conflict;
      if (ignored) {
        conflict = 'ignored';
      } else if (get(id) != null) {
        conflict = 'duplicate';
      } else if (byName(name) != null) {
        conflict = 'name_clash';
      }
      items.add(ScanItem(dictionary: dictionary, conflict: conflict, ignored: ignored));
    }
    return ScanResult(folder: folder, items: items);
  }

  ImportSummary importItems(
    List<Dictionary> items, {
    String conflict = 'skip',
    bool allowIgnored = false,
  }) {
    if (!const {'skip', 'overwrite', 'coexist'}.contains(conflict)) {
      throw ArgumentError('conflict 必须是 skip/overwrite/coexist');
    }
    var imported = 0;
    var skipped = 0;
    var overwritten = 0;
    final ids = <String>[];
    final errors = <String>[];
    for (final item in items) {
      final mdx = File(item.mdxPath);
      if (!mdx.existsSync() || !item.mdxPath.toLowerCase().endsWith('.mdx')) {
        skipped++;
        errors.add('${item.name}：MDX 文件不存在');
        continue;
      }
      final id = dictIdFor(item.mdxPath);
      final ignored = _isIgnored(id, item.mdxPath);
      if (ignored && !allowIgnored) {
        skipped++;
        errors.add('${item.name}：该词典已被移除（可先允许重新发现）');
        continue;
      }
      final assets = discoverAssets(item.mdxPath);
      final existing = get(id);
      if (ignored) {
        _db.execute('DELETE FROM dicts_ignored WHERE id = ? OR mdx_path = ?', [
          id,
          File(item.mdxPath).absolute.path,
        ]);
      }
      if (existing != null) {
        if (conflict != 'overwrite') {
          skipped++;
          continue;
        }
        _update(
          item.copyWith(
            id: existing.id,
            priority: existing.priority,
            enabled: true,
            userModified: false,
            mddPaths: assets.$2,
            cssPaths: assets.$1,
            available: true,
          ),
        );
        overwritten++;
        ids.add(existing.id);
        continue;
      }
      var name = item.name;
      if (byName(name) != null) {
        if (conflict != 'coexist') {
          skipped++;
          errors.add('$name：同名词典已存在');
          continue;
        }
        var suffix = 2;
        while (byName('$name ($suffix)') != null) {
          suffix++;
        }
        name = '$name ($suffix)';
      }
      final dictionary = item.copyWith(
        id: id,
        name: name,
        mddPaths: assets.$2,
        cssPaths: assets.$1,
        enabled: true,
        userModified: false,
        priority: _nextPriority(),
        available: true,
      );
      _insert(dictionary);
      imported++;
      ids.add(id);
    }
    return ImportSummary(
      imported: imported,
      skipped: skipped,
      overwritten: overwritten,
      ids: ids,
      errors: errors,
    );
  }

  void updateDictionary(
    String id, {
    List<String>? tags,
    List<String>? groups,
    bool? enabled,
    bool? allowScripts,
  }) {
    final existing = get(id);
    if (existing == null) throw ArgumentError('词典不存在：$id');
    _update(
      existing.copyWith(
        tags: tags,
        groups: groups,
        enabled: enabled,
        allowScripts: allowScripts,
        userModified: true,
      ),
    );
  }

  void batchToggle(List<String> ids, bool enabled) {
    for (final id in ids) {
      final existing = get(id);
      if (existing == null) continue;
      _update(existing.copyWith(enabled: enabled, userModified: true));
    }
  }

  void setPriority(List<String> orderedIds) {
    if (orderedIds.toSet().length != orderedIds.length) {
      throw ArgumentError('ordered_ids 不能重复');
    }
    _db.execute('BEGIN');
    try {
      for (var i = 0; i < orderedIds.length; i++) {
        _db.execute('UPDATE dicts SET priority = ? WHERE id = ?', [i, orderedIds[i]]);
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Remove registrations without touching source files. An archive row plus
  /// a tombstone prevents a source scan from silently re-adding the dictionary.
  void deleteDictionaries(List<String> ids) {
    final now = DateTime.now().toIso8601String();
    _db.execute('BEGIN');
    try {
      for (final id in ids) {
        final row = _db.select('SELECT * FROM dicts WHERE id = ?', [id]);
        if (row.isEmpty) continue;
        final values = row.first;
        _db.execute(
          'INSERT OR REPLACE INTO dicts_archive VALUES '
          '(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            values['id'],
            values['name'],
            values['dir'],
            values['mdx_path'],
            values['mdd_path'],
            values['css_path'],
            values['tags'],
            values['groups'],
            values['enabled'],
            values['user_modified'],
            values['priority'],
            values['css_paths'],
            values['mdd_paths'],
            values['allow_scripts'],
            values['origin'],
            values['source_uri'],
            now,
          ],
        );
        _db.execute(
          'INSERT OR REPLACE INTO dicts_ignored VALUES (?,?,?,?)',
          [values['id'], values['mdx_path'], values['name'], now],
        );
        _db.execute('DELETE FROM dicts WHERE id = ?', [id]);
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void restoreDictionaries(List<String> ids) {
    for (final id in ids) {
      final rows = _db.select('SELECT * FROM dicts_archive WHERE id = ?', [id]);
      if (rows.isEmpty) continue;
      final row = rows.first;
      final mdxPath = row['mdx_path'] as String? ?? '';
      if (!File(mdxPath).existsSync()) continue;
      if (get(id) != null) continue;
      _db.execute(
        'INSERT OR REPLACE INTO dicts SELECT '
        'id,name,dir,mdx_path,mdd_path,css_path,tags,groups,enabled,'
        'user_modified,priority,css_paths,mdd_paths,allow_scripts,origin,'
        'source_uri FROM dicts_archive WHERE id = ?',
        [id],
      );
      _db.execute('DELETE FROM dicts_archive WHERE id = ?', [id]);
      _db.execute('DELETE FROM dicts_ignored WHERE id = ?', [id]);
    }
  }

  void allowRediscover(List<String> ids) {
    for (final id in ids) {
      _db.execute('DELETE FROM dicts_ignored WHERE id = ?', [id]);
    }
  }

  List<RemovedDictionary> listRemoved() {
    final out = <RemovedDictionary>[];
    final archivedIds = <String>{};
    for (final row in _db.select('SELECT * FROM dicts_archive ORDER BY name')) {
      final id = row['id'] as String? ?? '';
      archivedIds.add(id);
      out.add(
        RemovedDictionary(
          id: id,
          name: (row['name'] as String?) ?? '',
          mdxPath: (row['mdx_path'] as String?) ?? '',
          deletedAt: (row['deleted_at'] as String?) ?? '',
          archived: true,
        ),
      );
    }
    for (final row in _db.select('SELECT * FROM dicts_ignored ORDER BY name')) {
      final id = row['id'] as String? ?? '';
      if (archivedIds.contains(id)) continue;
      out.add(
        RemovedDictionary(
          id: id,
          name: (row['name'] as String?) ?? '',
          mdxPath: (row['mdx_path'] as String?) ?? '',
          deletedAt: (row['ignored_at'] as String?) ?? '',
          archived: false,
        ),
      );
    }
    return out;
  }

  /// Sibling CSS files and MDD volumes for one MDX.
  /// Returns `(cssPaths, mddPaths)`.
  static (List<String>, List<String>) discoverAssets(String mdxPath) {
    final folder = Directory(p.dirname(mdxPath));
    final css = <String>[];
    final mdd = <String>[];
    if (!folder.existsSync()) return (css, mdd);
    final stem = p.basenameWithoutExtension(mdxPath).toLowerCase();
    try {
      for (final entity in folder.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final base = p.basename(entity.path);
        final lower = base.toLowerCase();
        if (lower.endsWith('.css')) {
          css.add(entity.path);
          continue;
        }
        if (lower == '$stem.mdd') {
          mdd.add(entity.path);
          continue;
        }
        if (lower.startsWith('$stem.') && lower.endsWith('.mdd')) {
          final middle = lower.substring(stem.length + 1, lower.length - 4);
          if (middle.isNotEmpty && int.tryParse(middle) != null) {
            mdd.add(entity.path);
          }
        }
      }
    } on FileSystemException {
      // Unreadable folders simply yield no assets.
    }
    css.sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()));
    mdd.sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()));
    return (css, mdd);
  }

  /// Export a dictionary row to a compact JSON-friendly map for tests.
  static String encodeTags(List<String> tags) => jsonEncode(tags);
}
