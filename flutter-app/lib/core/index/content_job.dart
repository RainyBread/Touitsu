import 'dart:async';
import 'dart:isolate';

import 'content_index.dart';

class ContentJobProgress {
  const ContentJobProgress({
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

class ContentJobTask {
  ContentJobTask._(this._isolate, this._receive, this.done);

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

  static Future<ContentJobTask> start({
    required List<({String name, String mdxPath, String indexDir})> dictionaries,
    void Function(ContentJobProgress progress)? onProgress,
    bool force = false,
  }) async {
    final receive = ReceivePort();
    final isolate = await Isolate.spawn(_contentWorker, {
      'port': receive.sendPort,
      'dictionaries': [
        for (final dictionary in dictionaries)
          {
            'name': dictionary.name,
            'mdx': dictionary.mdxPath,
            'indexDir': dictionary.indexDir,
          },
      ],
      'force': force,
    });
    final completer = Completer<void>();
    late final ContentJobTask task;
    receive.listen((message) {
      if (message is! Map) return;
      switch (message['type']) {
        case 'progress':
          onProgress?.call(
            ContentJobProgress(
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
    task = ContentJobTask._(isolate, receive, completer.future);
    return task;
  }
}

Future<void> _contentWorker(Map<String, Object?> args) async {
  final port = args['port'] as SendPort;
  final dictionaries = (args['dictionaries'] as List).cast<Map>();
  final force = args['force'] == true;
  try {
    for (var i = 0; i < dictionaries.length; i++) {
      final dictionary = dictionaries[i];
      final name = '${dictionary['name'] ?? ''}';
      final mdx = '${dictionary['mdx'] ?? ''}';
      final indexDir = '${dictionary['indexDir'] ?? ''}';
      await buildContentIndex(
        mdxPath: mdx,
        indexDir: indexDir,
        force: force,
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
  }
}
