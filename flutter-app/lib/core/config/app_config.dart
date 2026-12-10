import 'dart:convert';
import 'dart:io';

/// Persistent app settings. Network/LAN keys are intentionally absent.
class AppConfig {
  const AppConfig({
    this.sourceRoots = const [],
    this.allowDictionaryScripts = false,
    this.allowExternalResources = false,
    this.unidicPath = '',
    this.unidicLemma = false,
    this.masonryMode = 'row',
    this.coverageEnabled = true,
  });

  final List<String> sourceRoots;
  final bool allowDictionaryScripts;
  final bool allowExternalResources;
  final String unidicPath;
  final bool unidicLemma;
  final String masonryMode;
  final bool coverageEnabled;

  AppConfig copyWith({
    List<String>? sourceRoots,
    bool? allowDictionaryScripts,
    bool? allowExternalResources,
    String? unidicPath,
    bool? unidicLemma,
    String? masonryMode,
    bool? coverageEnabled,
  }) {
    return AppConfig(
      sourceRoots: sourceRoots ?? this.sourceRoots,
      allowDictionaryScripts:
          allowDictionaryScripts ?? this.allowDictionaryScripts,
      allowExternalResources:
          allowExternalResources ?? this.allowExternalResources,
      unidicPath: unidicPath ?? this.unidicPath,
      unidicLemma: unidicLemma ?? this.unidicLemma,
      masonryMode: masonryMode ?? this.masonryMode,
      coverageEnabled: coverageEnabled ?? this.coverageEnabled,
    );
  }

  Map<String, Object?> toJson() => {
        'source_roots': sourceRoots,
        'ranking': {
          'frequency': {'enabled': coverageEnabled, 'corpus_sort': false},
        },
        'security': {
          'allow_dictionary_scripts': allowDictionaryScripts,
          'allow_external_resources': allowExternalResources,
        },
        'unidic': {'path': unidicPath, 'backend': 'mecab'},
        'search': {
          'unidic_lemma': unidicLemma,
          'masonry_mode': masonryMode,
        },
      };

  static AppConfig fromJson(Map<String, Object?> json) {
    final ranking = _map(json['ranking']);
    final frequency = _map(ranking['frequency']);
    final security = _map(json['security']);
    final unidic = _map(json['unidic']);
    final search = _map(json['search']);
    final roots = <String>[
      for (final item in (json['source_roots'] as List?) ?? const [])
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    return AppConfig(
      sourceRoots: roots,
      allowDictionaryScripts: security['allow_dictionary_scripts'] == true,
      allowExternalResources: security['allow_external_resources'] == true,
      unidicPath: (unidic['path'] as String?)?.trim() ?? '',
      unidicLemma: search['unidic_lemma'] == true,
      masonryMode: search['masonry_mode'] == 'column' ? 'column' : 'row',
      coverageEnabled: frequency['enabled'] != false,
    );
  }

  static Map<String, Object?> _map(Object? value) =>
      value is Map ? value.map((key, item) => MapEntry('$key', item)) : const {};
}

class ConfigStore {
  ConfigStore(this.path);

  final String path;

  AppConfig load() {
    final file = File(path);
    if (!file.existsSync()) return const AppConfig();
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) return AppConfig.fromJson(decoded);
      if (decoded is Map) {
        return AppConfig.fromJson(
          decoded.map((key, value) => MapEntry('$key', value)),
        );
      }
    } on FormatException {
      // Corrupt config must never prevent startup; fall back to defaults.
    } on FileSystemException {
      // Ignore unreadable config.
    }
    return const AppConfig();
  }

  Future<void> save(AppConfig config) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(config.toJson()),
      flush: true,
    );
    if (Platform.isWindows && await file.exists()) {
      await file.delete();
    }
    await tmp.rename(path);
  }
}
