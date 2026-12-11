import 'dart:async';
import 'dart:isolate';

import '../readings/readings_index.dart';
import '../unidic/mecab_tokenizer.dart';

class ReadingsJobProgress {
  const ReadingsJobProgress({
    required this.dictName,
    required this.dictIndex,
    required this.dictTotal,
    required this.done,
    required this.total,
  });

  final String dictName;
  final int dictIndex;
  final int dictTotal;
  final int done;
  final int total;
}

class ReadingsJobTask {
  ReadingsJobTask._(this._isolate, this._receive, this.done);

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

  /// Build readings for several dictionaries inside one MeCab isolate (the
  /// dictionary is large; re-initializing per MDX would be wasteful).
  static Future<ReadingsJobTask> start({
    required List<({String name, String mdxPath, String indexDir})> dictionaries,
    required String unidicDir,
    required String cacheDbPath,
    void Function(ReadingsJobProgress progress)? onProgress,
  }) async {
    final receive = ReceivePort();
    final isolate = await Isolate.spawn(_readingsWorker, {
      'port': receive.sendPort,
      'dictionaries': [
        for (final dictionary in dictionaries)
          {
            'name': dictionary.name,
            'mdx': dictionary.mdxPath,
            'indexDir': dictionary.indexDir,
          },
      ],
      'unidic': unidicDir,
      'cache': cacheDbPath,
    });
    final completer = Completer<void>();
    late final ReadingsJobTask task;
    receive.listen((message) {
      if (message is! Map) return;
      switch (message['type']) {
        case 'progress':
          onProgress?.call(
            ReadingsJobProgress(
              dictName: '${message['name'] ?? ''}',
              dictIndex: (message['dictIndex'] as num?)?.toInt() ?? 0,
              dictTotal: (message['dictTotal'] as num?)?.toInt() ?? 0,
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
    task = ReadingsJobTask._(isolate, receive, completer.future);
    return task;
  }
}

Future<void> _readingsWorker(Map<String, Object?> args) async {
  final port = args['port'] as SendPort;
  final dictionaries = (args['dictionaries'] as List).cast<Map>();
  final unidicDir = args['unidic'] as String;
  final cache = args['cache'] as String;
  MecabTokenizer? tokenizer;
  try {
    tokenizer = MecabTokenizer.open(unidicDir);
    for (var i = 0; i < dictionaries.length; i++) {
      final dictionary = dictionaries[i];
      final name = '${dictionary['name'] ?? ''}';
      final mdx = '${dictionary['mdx'] ?? ''}';
      final indexDir = '${dictionary['indexDir'] ?? ''}';
      await buildReadingsIndex(
        mdxPath: mdx,
        indexDir: indexDir,
        tokenizer: tokenizer,
        cacheDbPath: cache,
        onProgress: (done, total) {
          port.send({
            'type': 'progress',
            'name': name,
            'dictIndex': i,
            'dictTotal': dictionaries.length,
            'done': done,
            'total': total,
          });
        },
      );
    }
    port.send({'type': 'done'});
  } catch (error) {
    port.send({'type': 'error', 'error': '$error'});
  } finally {
    tokenizer?.dispose();
  }
}
