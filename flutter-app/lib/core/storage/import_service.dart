import 'dart:io';

import 'package:path/path.dart' as p;

import '../../platform/storage_bridge.dart';
import '../catalog/catalog_repository.dart';
import '../models/dictionary.dart';
import '../storage/app_paths.dart';

class SafImportResult {
  const SafImportResult({
    required this.localFolder,
    required this.files,
  });

  final String localFolder;
  final List<CopiedFile> files;
}

class UnidicCandidate {
  const UnidicCandidate({
    required this.uri,
    required this.path,
    required this.name,
  });

  final String uri;
  final String path;
  final String name;
}

/// Import orchestration shared by the library/import UI.
class ImportService {
  ImportService({
    required this.paths,
    required this.catalog,
    this.bridge = const StorageBridge(),
  });

  final AppPaths paths;
  final CatalogRepository catalog;
  final StorageBridge bridge;

  Future<bool> hasDirectAccess() => bridge.isAllFilesAccess();

  Future<void> requestDirectAccess() async {
    await bridge.openAllFilesSettings();
  }

  Future<List<String>> storageRoots() async {
    final roots = await bridge.storageRoots();
    if (roots.isNotEmpty) return roots;
    return const ['/storage/emulated/0'];
  }

  /// List direct child directories for the in-app folder browser.
  List<String> listDirectories(String path) {
    try {
      final dirs = <String>[];
      for (final entity in Directory(path).listSync(followLinks: false)) {
        if (entity is Directory) dirs.add(entity.path);
      }
      dirs.sort((a, b) => p.basename(a).toLowerCase().compareTo(
            p.basename(b).toLowerCase(),
          ));
      return dirs;
    } on FileSystemException {
      return const [];
    }
  }

  ScanResult scanDirectFolder(String folder) => catalog.scanFolder(folder);

  ImportSummary importPreview(List<Dictionary> items, {String conflict = 'skip'}) {
    return catalog.importItems(items, conflict: conflict);
  }

  /// Recursively locate compiled UniDic folders (`sys.dic` + `dicrc`).
  Future<List<String>> findUnidicFolders(
    String root, {
    int maxDepth = 8,
  }) async {
    final out = <String>[];
    final visited = <String>{};
    Future<void> walk(Directory directory, int depth) async {
      if (depth > maxDepth || out.length >= 20) return;
      final path = directory.absolute.path;
      if (!visited.add(path)) return;
      try {
        final entries = directory.listSync(followLinks: false);
        var hasSys = false;
        var hasDicrc = false;
        for (final entity in entries) {
          if (entity is! File) continue;
          final name = p.basename(entity.path).toLowerCase();
          if (name == 'sys.dic') hasSys = true;
          if (name == 'dicrc') hasDicrc = true;
        }
        if (hasSys && hasDicrc) {
          out.add(path);
          return;
        }
        for (final entity in entries) {
          if (entity is Directory) {
            final name = p.basename(entity.path);
            if (name.startsWith('.')) continue;
            await walk(entity, depth + 1);
          }
        }
      } on FileSystemException {
        // Skip unreadable folders.
      }
    }

    await walk(Directory(root), 0);
    return out;
  }

  /// SAF: pick a tree and list the UniDic folders inside it.
  Future<List<UnidicCandidate>> pickUnidicCandidates() async {
    final uri = await bridge.pickTree();
    if (uri == null) return const [];
    final entries = await bridge.listTree(uri);
    final byParent = <String, Set<String>>{};
    for (final entry in entries) {
      if (entry.isDir) continue;
      final parent = p.posix.dirname(entry.path);
      (byParent[parent.isEmpty ? '.' : parent] ??= <String>{}).add(
        entry.name.toLowerCase(),
      );
    }
    final candidates = <UnidicCandidate>[];
    for (final entry in entries) {
      if (!entry.isDir) continue;
      final key = entry.path.isEmpty ? '.' : entry.path;
      final names = byParent[key];
      if (names == null) continue;
      if (names.contains('sys.dic') && names.contains('dicrc')) {
        candidates.add(
          UnidicCandidate(
            uri: entry.uri,
            path: entry.path,
            name: entry.name,
          ),
        );
      }
    }
    candidates.sort((a, b) => a.path.length.compareTo(b.path.length));
    return candidates;
  }

  /// SAF: copy one chosen UniDic folder into app-private storage.
  Future<String?> copyUnidicCandidate(UnidicCandidate candidate) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final dest = p.join(paths.unidicDir, 'unidic_$stamp');
    final files = await bridge.copyTree(candidate.uri, dest);
    if (files.isEmpty || !File(p.join(dest, 'sys.dic')).existsSync()) {
      return null;
    }
    return dest;
  }

  /// SAF: copy the selected tree into app-private storage before scanning.
  /// This preserves sibling .mdd/.css files for MDX dictionaries.
  Future<SafImportResult?> copySafTreeToImports() async {
    final uri = await bridge.pickTree();
    if (uri == null) return null;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final dest = p.join(paths.importsDir, 'saf_$stamp');
    final files = await bridge.copyTree(uri, dest);
    if (files.isEmpty) return null;
    return SafImportResult(localFolder: dest, files: files);
  }

  /// Find a nested directory containing `sys.dic` + `dicrc` after a copy.
  String? findNestedUnidic(String folder) {
    final stack = <Directory>[Directory(folder)];
    var depth = 0;
    while (stack.isNotEmpty && depth < 12) {
      final next = <Directory>[];
      for (final directory in stack) {
        try {
          final entries = directory.listSync(followLinks: false);
          var hasSys = false;
          var hasDicrc = false;
          for (final entity in entries) {
            if (entity is File) {
              final name = p.basename(entity.path).toLowerCase();
              if (name == 'sys.dic') hasSys = true;
              if (name == 'dicrc') hasDicrc = true;
            }
          }
          if (hasSys && hasDicrc) return directory.path;
          for (final entity in entries) {
            if (entity is Directory && !p.basename(entity.path).startsWith('.')) {
              next.add(entity);
            }
          }
        } on FileSystemException {
          // Skip unreadable folders.
        }
      }
      stack
        ..clear()
        ..addAll(next);
      depth++;
    }
    return null;
  }
}
