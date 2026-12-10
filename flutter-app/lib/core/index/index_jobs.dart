import 'dart:async';
import 'dart:isolate';

import 'key_index.dart';

class IndexBuildCancelled implements Exception {
  @override
  String toString() => '索引构建已取消';
}

/// Handle for one background key-index build. The isolate reports progress
/// over a port; cancel kills it (a stray `.tmp` file is removed by the next
/// build/startup cleanup).
class IndexBuildTask {
  IndexBuildTask._(this._isolate, this._receive, this.done);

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

  static Future<IndexBuildTask> start({
    required String mdxPath,
    required String dbPath,
    void Function(int done, int total)? onProgress,
  }) async {
    final receive = ReceivePort();
    final isolate = await Isolate.spawn(_keyIndexWorker, {
      'port': receive.sendPort,
      'mdx': mdxPath,
      'db': dbPath,
    });
    final completer = Completer<void>();
    late final IndexBuildTask task;
    receive.listen((message) {
      if (message is! Map) return;
      switch (message['type']) {
        case 'progress':
          final done = (message['done'] as num?)?.toInt() ?? 0;
          final total = (message['total'] as num?)?.toInt() ?? 0;
          onProgress?.call(done, total);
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
    task = IndexBuildTask._(isolate, receive, completer.future);
    return task;
  }
}

Future<void> _keyIndexWorker(Map<String, Object?> args) async {
  final port = args['port'] as SendPort;
  final mdxPath = args['mdx'] as String;
  final dbPath = args['db'] as String;
  try {
    await buildKeyIndex(
      mdxPath: mdxPath,
      dbPath: dbPath,
      onProgress: (progress) => port.send({
        'type': 'progress',
        'done': progress.done,
        'total': progress.total,
      }),
    );
    port.send({'type': 'done'});
  } catch (error) {
    port.send({'type': 'error', 'error': '$error'});
  }
}
