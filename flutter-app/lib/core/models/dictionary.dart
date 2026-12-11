import 'dart:convert';
import 'dart:io' show File;

/// A registered source dictionary. Mirrors the desktop catalog row; JSON
/// arrays are stored as lists of strings.
class Dictionary {
  const Dictionary({
    required this.id,
    required this.name,
    required this.dir,
    required this.mdxPath,
    required this.mddPaths,
    required this.cssPaths,
    required this.tags,
    required this.groups,
    required this.enabled,
    required this.userModified,
    required this.priority,
    required this.allowScripts,
    required this.available,
    this.origin = 'direct',
    this.sourceUri,
  });

  final String id;
  final String name;
  final String dir;
  final String mdxPath;
  final List<String> mddPaths;
  final List<String> cssPaths;
  final List<String> tags;
  final List<String> groups;
  final bool enabled;
  final bool userModified;
  final int priority;

  /// null = inherit global, true = allow dictionary scripts, false = deny.
  final bool? allowScripts;
  final bool available;

  /// `direct` for in-place imports, `saf` for app-private copies.
  final String origin;
  final String? sourceUri;

  bool get missing => !available;

  String get primaryTag => tags.isNotEmpty ? tags.first : 'other';

  Dictionary copyWith({
    String? id,
    String? name,
    String? dir,
    String? mdxPath,
    List<String>? mddPaths,
    List<String>? cssPaths,
    List<String>? tags,
    List<String>? groups,
    bool? enabled,
    bool? userModified,
    int? priority,
    bool? allowScripts,
    bool? available,
    String? origin,
    String? sourceUri,
  }) {
    return Dictionary(
      id: id ?? this.id,
      name: name ?? this.name,
      dir: dir ?? this.dir,
      mdxPath: mdxPath ?? this.mdxPath,
      mddPaths: mddPaths ?? this.mddPaths,
      cssPaths: cssPaths ?? this.cssPaths,
      tags: tags ?? this.tags,
      groups: groups ?? this.groups,
      enabled: enabled ?? this.enabled,
      userModified: userModified ?? this.userModified,
      priority: priority ?? this.priority,
      allowScripts: allowScripts ?? this.allowScripts,
      available: available ?? this.available,
      origin: origin ?? this.origin,
      sourceUri: sourceUri ?? this.sourceUri,
    );
  }

  Map<String, Object?> toDbRow() {
    return {
      'id': id,
      'name': name,
      'dir': dir,
      'mdx_path': mdxPath,
      'mdd_path': mddPaths.isNotEmpty ? mddPaths.first : null,
      'css_path': cssPaths.isNotEmpty ? cssPaths.first : null,
      'tags': jsonEncode(tags),
      'groups': jsonEncode(groups),
      'enabled': enabled ? 1 : 0,
      'user_modified': userModified ? 1 : 0,
      'priority': priority,
      'css_paths': jsonEncode(cssPaths),
      'mdd_paths': jsonEncode(mddPaths),
      'allow_scripts': allowScripts == null ? null : (allowScripts! ? 1 : 0),
      'origin': origin,
      'source_uri': sourceUri,
    };
  }

  static Dictionary fromDbRow(Map<String, Object?> row) {
    final mdxPath = (row['mdx_path'] as String?) ?? '';
    final available = mdxPath.isNotEmpty && _isReadableFile(mdxPath);
    final tags = _jsonList(row['tags'], fallback: null);
    return Dictionary(
      id: (row['id'] as String?) ?? '',
      name: (row['name'] as String?) ?? '',
      dir: (row['dir'] as String?) ?? '',
      mdxPath: mdxPath,
      mddPaths: _jsonList(row['mdd_paths'], fallback: row['mdd_path']),
      cssPaths: _jsonList(row['css_paths'], fallback: row['css_path']),
      tags: tags.isEmpty ? const ['other'] : tags,
      groups: _jsonList(row['groups'], fallback: null),
      enabled: ((row['enabled'] as int?) ?? 1) != 0,
      userModified: ((row['user_modified'] as int?) ?? 0) != 0,
      priority: (row['priority'] as int?) ?? 0,
      allowScripts: switch (row['allow_scripts']) {
        final int value => value != 0,
        _ => null,
      },
      available: available,
      origin: (row['origin'] as String?) ?? 'direct',
      sourceUri: row['source_uri'] as String?,
    );
  }

  static List<String> _jsonList(Object? raw, {Object? fallback}) {
    Object? value = raw;
    if (value == null && fallback != null) {
      return [fallback as String];
    }
    if (value is String) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return const [];
      }
    }
    if (value is List) {
      return [
        for (final item in value)
          if (item != null) item.toString(),
      ];
    }
    return const [];
  }

  static bool _isReadableFile(String path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  @override
  String toString() => 'Dictionary($id, $name, enabled=$enabled)';
}
