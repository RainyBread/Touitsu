import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/catalog/catalog_repository.dart';
import '../core/config/app_config.dart';
import '../core/content/content_server.dart';
import '../core/index/content_job.dart';
import '../core/index/coverage_index.dart' as coverage;
import '../core/index/index_jobs.dart';
import '../core/index/key_index.dart';
import '../core/index/readings_job.dart';
import '../core/index/recommend_job.dart';
import '../core/jobs/maintenance_gate.dart';
import '../core/recommend/recommend_service.dart';
import '../core/models/dictionary.dart';
import '../core/search/lookup_service.dart';
import '../core/state/ui_state.dart';
import '../core/storage/app_paths.dart';
import '../core/storage/import_service.dart';
import '../core/unidic/mecab_worker.dart';

class JobStatus {
  const JobStatus({
    required this.label,
    this.done = 0,
    this.total = 0,
    this.running = false,
    this.error,
  });

  final String label;
  final int done;
  final int total;
  final bool running;
  final String? error;

  double? get percent => total > 0 ? done / total : null;
}

/// Owns long-lived services and persisted settings. UI controllers read from
/// this object; it never holds widget state.
class AppState extends ChangeNotifier {
  AppState({
    required this.paths,
    required this.catalog,
    required this.configStore,
    required this.uiStore,
    required this.config,
    required this.ui,
  });

  final AppPaths paths;
  final CatalogRepository catalog;
  final ConfigStore configStore;
  final UiStateStore uiStore;

  AppConfig config;
  UiState ui;
  late final LookupService lookup;
  late final ImportService importService;
  late final RecommendService recommend;

  /// Today's shelf / explore are explicit opt-in features; keep their loading
  /// state separate from the global job line when possible.
  bool recommendBuilding = false;
  final MaintenanceGate _maintenance = MaintenanceGate();

  bool get maintenanceBusy => _maintenance.busy;
  bool get maintenanceRunning => _maintenance.running;

  Future<void> _runMaintenance(Future<void> Function() task) {
    final future = _maintenance.run(task);
    notifyListeners();
    return future.whenComplete(notifyListeners);
  }

  ContentServer? contentServer;
  MecabWorker? _mecab;
  bool ready = false;
  bool mecabReady = false;
  String? mecabError;
  String? statusMessage;
  JobStatus? job;
  List<Dictionary> dictionaries = const [];

  bool get serverReady => contentServer != null;

  Future<void> initialize() async {
    lookup = LookupService(indexDir: paths.indexDir);
    importService = ImportService(paths: paths, catalog: catalog);
    recommend = RecommendService(
      dataDir: paths.supportDir,
      indexDir: paths.indexDir,
    );
    await refreshDictionaries();
    contentServer = ContentServer(
      indexDir: paths.indexDir,
      dictionariesProvider: () => dictionaries,
      allowScriptsFor: allowScriptsFor,
      allowExternalResources: () => config.allowExternalResources,
    );
    try {
      await contentServer!.start();
    } catch (error) {
      statusMessage = '本地内容服务启动失败：$error';
    }
    ready = true;
    notifyListeners();
    if (config.sourceRoots.isNotEmpty) {
      unawaited(scanSourceRoots());
    }
    if (config.unidicPath.isNotEmpty) {
      unawaited(ensureMecab());
    }
  }

  bool allowScriptsFor(Dictionary dictionary) =>
      dictionary.allowScripts ?? config.allowDictionaryScripts;

  Future<void> refreshDictionaries() async {
    dictionaries = catalog.list();
    notifyListeners();
  }

  Future<void> updateConfig(AppConfig next) async {
    final unidicChanged = next.unidicPath != config.unidicPath;
    config = next;
    await configStore.save(next);
    notifyListeners();
    if (unidicChanged) {
      await ensureMecab();
    }
  }

  Future<void> updateUi(UiState next) async {
    ui = next;
    await uiStore.save(next);
    notifyListeners();
  }

  Future<void> scanSourceRoots() async {
    if (config.sourceRoots.isEmpty) return;
    job = const JobStatus(label: '扫描词典源', running: true);
    notifyListeners();
    try {
      catalog.scanSourceRoots(config.sourceRoots);
      await refreshDictionaries();
      job = null;
    } catch (error) {
      job = JobStatus(label: '扫描词典源失败', error: '$error');
    }
    notifyListeners();
  }

  Future<ImportSummary> importItems(
    List<Dictionary> items, {
    String conflict = 'skip',
  }) async {
    final summary = catalog.importItems(items, conflict: conflict);
    await refreshDictionaries();
    final imported = <Dictionary>[];
    for (final id in summary.ids) {
      final dictionary = catalog.get(id);
      if (dictionary != null) imported.add(dictionary);
    }
    if (imported.isNotEmpty) {
      unawaited(buildKeyIndexes(imported));
    }
    return summary;
  }

  Future<void> batchToggle(List<String> ids, bool enabled) async {
    catalog.batchToggle(ids, enabled);
    await refreshDictionaries();
  }

  Future<void> updateDictionary(
    String id, {
    List<String>? tags,
    List<String>? groups,
    bool? enabled,
    bool? allowScripts,
  }) async {
    catalog.updateDictionary(
      id,
      tags: tags,
      groups: groups,
      enabled: enabled,
      allowScripts: allowScripts,
    );
    await refreshDictionaries();
  }

  Future<void> deleteDictionaries(List<String> ids) async {
    catalog.deleteDictionaries(ids);
    await refreshDictionaries();
  }

  Future<void> restoreDictionaries(List<String> ids) async {
    catalog.restoreDictionaries(ids);
    await refreshDictionaries();
  }

  Future<void> setPriority(List<String> ids) async {
    catalog.setPriority(ids);
    await refreshDictionaries();
  }

  bool _buildRunning = false;

  /// Build/refresh key indexes sequentially, surfacing progress as [job].
  Future<void> buildKeyIndexes(Iterable<Dictionary> targets) {
    final list = List<Dictionary>.of(targets);
    return _runMaintenance(() => _buildKeyIndexesNow(list));
  }

  Future<void> _buildKeyIndexesNow(Iterable<Dictionary> targets) async {
    if (_buildRunning) return;
    final pending = <Dictionary>[];
    for (final dictionary in targets) {
      if (!dictionary.available || dictionary.mdxPath.isEmpty) continue;
      final db = keyIndexPath(paths.indexDir, dictionary.mdxPath);
      if (!indexIsCurrent(db, dictionary.mdxPath)) pending.add(dictionary);
    }
    if (pending.isEmpty) return;
    _buildRunning = true;
    try {
      for (var i = 0; i < pending.length; i++) {
        final dictionary = pending[i];
        final db = keyIndexPath(paths.indexDir, dictionary.mdxPath);
        job = JobStatus(
          label: '建立索引：${dictionary.name}',
          done: 0,
          total: 1,
          running: true,
        );
        notifyListeners();
        final task = await IndexBuildTask.start(
          mdxPath: dictionary.mdxPath,
          dbPath: db,
          onProgress: (done, total) {
            job = JobStatus(
              label: '建立索引：${dictionary.name}',
              done: done,
              total: total,
              running: true,
            );
            notifyListeners();
          },
        );
        await task.done;
        job = JobStatus(
          label: '索引完成：${dictionary.name}（${i + 1}/${pending.length}）',
          done: 1,
          total: 1,
        );
        notifyListeners();
      }
    } catch (error) {
      job = JobStatus(label: '建立索引失败', error: '$error');
    } finally {
      _buildRunning = false;
      notifyListeners();
    }
  }

  bool _readingsRunning = false;

  /// Build the kanji -> kana reading table for every enabled dictionary.
  /// Runs in one MeCab isolate and shares the global reading cache.
  Future<void> buildAllReadings() {
    return _runMaintenance(_buildAllReadingsNow);
  }

  Future<void> _buildAllReadingsNow() async {
    if (_readingsRunning) return;
    if (!mecabReady || config.unidicPath.trim().isEmpty) {
      job = const JobStatus(
        label: '读音索引需要可用的 UniDic',
        error: '请先在设置中选择并初始化 UniDic',
      );
      notifyListeners();
      return;
    }
    final targets = <Dictionary>[];
    for (final dictionary in enabledDictionaries) {
      final indexPath = keyIndexPath(paths.indexDir, dictionary.mdxPath);
      if (File(indexPath).existsSync()) targets.add(dictionary);
    }
    if (targets.isEmpty) {
      job = const JobStatus(label: '没有可构建读音的词典', error: '请先导入词典并建立键索引');
      notifyListeners();
      return;
    }
    _readingsRunning = true;
    job = JobStatus(label: '构建读音索引（${targets.length} 部）', running: true);
    notifyListeners();
    try {
      final task = await ReadingsJobTask.start(
        dictionaries: [
          for (final dictionary in targets)
            (
              name: dictionary.name,
              mdxPath: dictionary.mdxPath,
              indexDir: paths.indexDir,
            ),
        ],
        unidicDir: config.unidicPath,
        cacheDbPath: paths.readingsCacheDb,
        onProgress: (progress) {
          job = JobStatus(
            label:
                '读音：${progress.dictName}（${progress.dictIndex + 1}/${progress.dictTotal}）',
            done: progress.done,
            total: progress.total,
            running: true,
          );
          notifyListeners();
        },
      );
      await task.done;
      job = JobStatus(
        label: '读音索引完成（${targets.length} 部）',
        done: targets.length,
        total: targets.length,
      );
    } catch (error) {
      job = JobStatus(label: '读音索引构建失败', error: '$error');
    } finally {
      _readingsRunning = false;
      notifyListeners();
    }
  }

  bool _contentRunning = false;

  /// Build definition-body FTS indexes for every enabled dictionary. This is
  /// explicitly user-triggered because it reads every record and can be slow.
  Future<void> buildAllContentIndexes({bool force = false}) {
    return _runMaintenance(() => _buildAllContentIndexesNow(force: force));
  }

  Future<void> _buildAllContentIndexesNow({required bool force}) async {
    if (_contentRunning) return;
    final targets = enabledDictionaries;
    if (targets.isEmpty) {
      job = const JobStatus(label: '没有可建立正文索引的词典');
      notifyListeners();
      return;
    }
    // The content job would otherwise call ensureKeyIndex() inside its own
    // isolate. On Android that raced a separate key-index build and parsed the
    // same large MDX twice; finish key indexes first under the same gate.
    await _buildKeyIndexesNow(targets);
    _contentRunning = true;
    job = JobStatus(label: '建立正文索引（${targets.length} 部）', running: true);
    notifyListeners();
    try {
      final task = await ContentJobTask.start(
        dictionaries: [
          for (final dictionary in targets)
            (
              name: dictionary.name,
              mdxPath: dictionary.mdxPath,
              indexDir: paths.indexDir,
            ),
        ],
        force: force,
        onProgress: (progress) {
          job = JobStatus(
            label:
                '正文：${progress.dictName}（${progress.dictIndex + 1}/${progress.dictTotal}）',
            done: progress.done,
            total: progress.total,
            running: true,
          );
          notifyListeners();
        },
      );
      await task.done;
      job = JobStatus(
        label: '正文索引完成（${targets.length} 部）',
        done: targets.length,
        total: targets.length,
      );
    } catch (error) {
      job = JobStatus(label: '正文索引构建失败', error: '$error');
    } finally {
      _contentRunning = false;
      notifyListeners();
    }
  }

  /// True when a dictionary has a current definition-body index.
  bool hasCurrentContentIndex(Dictionary dictionary) {
    final path =
        '${paths.indexDir}${Platform.pathSeparator}${dictionary.id}.content.db';
    return File(path).existsSync();
  }

  Map<String, int> coverageFor(Iterable<String> words) =>
      coverage.coverageFor(dataDir: paths.supportDir, words: words);

  Future<void> rebuildCoverageIndex() {
    return _runMaintenance(_rebuildCoverageIndexNow);
  }

  Future<void> _rebuildCoverageIndexNow() async {
    // Coverage reads the key indexes in the UI isolate. Build any missing or
    // stale ones in the usual background isolate first; otherwise
    // ensureKeyIndex() inside the coverage loop would parse a large MDX on the
    // UI isolate.
    await _buildKeyIndexesNow(enabledDictionaries);
    job = const JobStatus(label: '重建收录度索引', running: true);
    notifyListeners();
    try {
      final result = await coverage.rebuildCoverage(
        dataDir: paths.supportDir,
        dictionaries: enabledDictionaries,
        indexDir: paths.indexDir,
        onProgress: (done, total) {
          job = JobStatus(
            label: '重建收录度索引',
            done: done,
            total: total,
            running: true,
          );
          notifyListeners();
        },
      );
      job = JobStatus(
        label: '收录度完成：${result.words} 词 / ${result.dictsUsed} 部',
        done: 1,
        total: 1,
      );
    } catch (error) {
      job = JobStatus(label: '收录度重建失败', error: '$error');
    }
    notifyListeners();
  }

  Map<String, Object?> recommendStatus() {
    final signature = recommend.dictSignature(dictionaries);
    return recommend.poolStatus(signature: signature);
  }

  Future<void> buildRecommendPool() {
    return _runMaintenance(_buildRecommendPoolNow);
  }

  Future<void> _buildRecommendPoolNow() async {
    if (recommendBuilding) return;
    final hasThesaurus = enabledDictionaries.any(
      (dictionary) => dictionary.tags.contains('thesaurus'),
    );
    if (!hasThesaurus) {
      job = const JobStatus(label: '今日词单需要类语词典', error: '请导入并启用带「类语」标签的词典');
      notifyListeners();
      return;
    }
    recommendBuilding = true;
    job = const JobStatus(label: '构建今日词单', running: true);
    notifyListeners();
    try {
      final task = await RecommendJobTask.start(
        dataDir: paths.supportDir,
        indexDir: paths.indexDir,
        dictionaries: enabledDictionaries,
        unidicDir: mecabReady ? config.unidicPath : null,
        readingsCacheDb: paths.readingsCacheDb,
        onProgress: (progress) {
          job = JobStatus(
            label: '今日词单：${progress.phase}',
            done: progress.done,
            total: progress.total,
            running: true,
          );
          notifyListeners();
        },
      );
      await task.done;
      job = const JobStatus(label: '今日词单已准备好', done: 1, total: 1);
    } catch (error) {
      job = JobStatus(label: '今日词单构建失败', error: '$error');
    } finally {
      recommendBuilding = false;
      notifyListeners();
    }
  }

  Map<String, Object?> recommendToday({
    String? day,
    int rotation = 0,
    String? familiar,
  }) {
    return recommend.selectToday(
      day: day,
      rotation: rotation,
      familiar: familiar,
    );
  }

  Future<Map<String, Object?>> recommendExplore({
    String sourceType = '',
    String query = '',
    int offset = 0,
    int limit = 12,
  }) async {
    var result = recommend.explore(
      sourceType: sourceType,
      query: query,
      offset: offset,
      limit: limit,
    );
    final total = (result['total'] as num?)?.toInt() ?? 0;
    final trimmed = query.trim();
    if (total == 0 &&
        trimmed.length >= 2 &&
        (sourceType.isEmpty || sourceType == 'thesaurus')) {
      try {
        final live = await recommend.liveExplore(
          query: trimmed,
          dictionaries: enabledDictionaries,
          readingsCacheDb: paths.readingsCacheDb,
        );
        final rows = (live['rows'] as List?) ?? const [];
        if (rows.isNotEmpty) {
          final page = rows.skip(offset).take(limit).toList();
          result = {
            ...result,
            'rows': page,
            'total': rows.length,
            'live': true,
          };
        }
      } catch (_) {
        // Keep the normal not-ready result.
      }
    }
    return result;
  }

  Future<void> ensureMecab() async {
    _mecab?.dispose();
    _mecab = null;
    mecabReady = false;
    mecabError = null;
    final dir = config.unidicPath.trim();
    if (dir.isEmpty) {
      notifyListeners();
      return;
    }
    if (!File('$dir${Platform.pathSeparator}sys.dic').existsSync()) {
      mecabError = 'UniDic 目录缺少 sys.dic：$dir';
      notifyListeners();
      return;
    }
    try {
      final worker = await MecabWorker.spawn();
      await worker.init(dir);
      _mecab = worker;
      mecabReady = true;
    } catch (error) {
      mecabError = 'UniDic 初始化失败：$error';
      mecabReady = false;
    }
    notifyListeners();
  }

  MecabWorker? get mecab => _mecab;

  List<String> get allTags {
    final tags = <String>{};
    for (final dictionary in dictionaries) {
      tags.addAll(dictionary.tags);
    }
    if (tags.isEmpty) tags.add('other');
    return tags.toList();
  }

  List<Dictionary> get enabledDictionaries => [
    for (final dictionary in dictionaries)
      if (dictionary.enabled && dictionary.available) dictionary,
  ];

  @override
  void dispose() {
    contentServer?.stop();
    lookup.dispose();
    _mecab?.dispose();
    catalog.close();
    super.dispose();
  }
}
