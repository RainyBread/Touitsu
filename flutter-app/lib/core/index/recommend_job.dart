import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../models/dictionary.dart';
import '../recommend/recommend_service.dart';
import '../unidic/mecab_tokenizer.dart';

class RecommendJobProgress {
  const RecommendJobProgress({
    required this.phase,
    required this.done,
    required this.total,
  });

  final String phase;
  final int done;
  final int total;
}

class RecommendJobTask {
  RecommendJobTask._(this._isolate, this._receive, this.done);

  final Isolate _isolate;
  final ReceivePort _receive;
  final Future<void> done;
  bool _finished = false;

  void cancel() {
    if (_finished) return;
    _finished = true;
    _isolate.kill(priority: Isolate.immediate);
    _receive.close();
  }

  static Future<RecommendJobTask> start({
    required String dataDir,
    required String indexDir,
    required List<Dictionary> dictionaries,
    required String? unidicDir,
    required String? readingsCacheDb,
    void Function(RecommendJobProgress progress)? onProgress,
  }) async {
    final receive = ReceivePort();
    final isolate = await Isolate.spawn(_recommendWorker, {
      'port': receive.sendPort,
      'dataDir': dataDir,
      'indexDir': indexDir,
      'unidic': unidicDir,
      'cache': readingsCacheDb,
      'dicts': [
        for (final dictionary in dictionaries)
          {
            'id': dictionary.id,
            'name': dictionary.name,
            'dir': dictionary.dir,
            'mdx': dictionary.mdxPath,
            'mdd': dictionary.mddPaths,
            'css': dictionary.cssPaths,
            'tags': dictionary.tags,
            'groups': dictionary.groups,
            'enabled': dictionary.enabled,
            'userModified': dictionary.userModified,
            'priority': dictionary.priority,
            'allowScripts': dictionary.allowScripts,
            'available': dictionary.available,
            'origin': dictionary.origin,
            'sourceUri': dictionary.sourceUri,
          },
      ],
    });
    final completer = Completer<void>();
    late final RecommendJobTask task;
    receive.listen((message) {
      if (message is! Map) return;
      switch (message['type']) {
        case 'progress':
          onProgress?.call(
            RecommendJobProgress(
              phase: '${message['phase'] ?? ''}',
              done: (message['done'] as num?)?.toInt() ?? 0,
              total: (message['total'] as num?)?.toInt() ?? 0,
            ),
          );
        case 'done':
          task._finished = true;
          receive.close();
          if (!completer.isCompleted) completer.complete();
        case 'error':
          task._finished = true;
          receive.close();
          if (!completer.isCompleted) {
            completer.completeError(StateError('${message['error']}'));
          }
      }
    });
    task = RecommendJobTask._(isolate, receive, completer.future);
    return task;
  }
}

Future<void> _recommendWorker(Map<String, Object?> args) async {
  final port = args['port'] as SendPort;
  final dataDir = args['dataDir'] as String;
  final indexDir = args['indexDir'] as String;
  final unidicDir = args['unidic'] as String?;
  final cache = args['cache'] as String?;
  final rawDicts = (args['dicts'] as List).cast<Map>();
  MecabTokenizer? tokenizer;
  try {
    final dictionaries = <Dictionary>[
      for (final raw in rawDicts)
        Dictionary(
          id: '${raw['id'] ?? ''}',
          name: '${raw['name'] ?? ''}',
          dir: '${raw['dir'] ?? ''}',
          mdxPath: '${raw['mdx'] ?? ''}',
          mddPaths: _strings(raw['mdd']),
          cssPaths: _strings(raw['css']),
          tags: _strings(raw['tags']),
          groups: _strings(raw['groups']),
          enabled: raw['enabled'] != false,
          userModified: raw['userModified'] == true,
          priority: (raw['priority'] as num?)?.toInt() ?? 0,
          allowScripts: raw['allowScripts'] as bool?,
          available: raw['available'] != false,
          origin: '${raw['origin'] ?? 'direct'}',
          sourceUri: raw['sourceUri'] as String?,
        ),
    ];
    WordFilter? filter;
    if (unidicDir != null &&
        unidicDir.isNotEmpty &&
        File('$unidicDir${Platform.pathSeparator}sys.dic').existsSync()) {
      tokenizer = MecabTokenizer.open(unidicDir);
      filter = tokenizer.posAllowed;
    }
    final service = RecommendService(
      dataDir: dataDir,
      indexDir: indexDir,
      wordFilter: filter,
    );
    await service.buildPool(
      dictionaries: dictionaries,
      readingsCacheDb: cache,
      onProgress: (progress) {
        port.send({
          'type': 'progress',
          'phase': progress.phase,
          'done': progress.done,
          'total': progress.total,
        });
      },
    );
    port.send({'type': 'done'});
  } catch (error) {
    port.send({'type': 'error', 'error': '$error'});
  } finally {
    tokenizer?.dispose();
  }
}

List<String> _strings(Object? value) {
  if (value is! List) return const [];
  return [for (final item in value) if (item != null) '$item'];
}
