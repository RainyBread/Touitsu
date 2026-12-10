import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// All mutable Touitsu state lives under the app support directory. Source
/// dictionaries stay read-only; SAF imports are copied into `imports/`.
class AppPaths {
  AppPaths(this.supportDir);

  final String supportDir;

  String get indexDir => _join('index');
  String get catalogDb => _join('catalog.db');
  String get configFile => _join('config.json');
  String get uiStateFile => _join('ui_state.json');
  String get readingsCacheDb => _join('readings_cache.db');
  String get frequencyDb => _join('frequency.db');
  String get recommendDb => _join('recommend.db');
  String get importsDir => _join('imports');
  String get unidicDir => _join('unidic');
  String get exportsDir => _join('exports');

  String _join(String name) => '$supportDir${Platform.pathSeparator}$name';

  static Future<AppPaths> load() async {
    final directory = await getApplicationSupportDirectory();
    final paths = AppPaths(directory.path);
    await paths.ensure();
    return paths;
  }

  Future<void> ensure() async {
    for (final path in [supportDir, indexDir, importsDir, unidicDir, exportsDir]) {
      await Directory(path).create(recursive: true);
    }
  }
}
