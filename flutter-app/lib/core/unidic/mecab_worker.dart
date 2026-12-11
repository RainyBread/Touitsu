import 'dart:async';
import 'dart:isolate';

import '../models/morpheme.dart';
import 'mecab_tokenizer.dart';

/// Long-lived MeCab isolate. MeCab is not reentrant and dictionary loading is
/// expensive, so all UI-time tokenization goes through one serial worker.
class MecabWorker {
  MecabWorker._(this._isolate, this._initPort, this._ready);

  final Isolate _isolate;
  final ReceivePort _initPort;
  final Completer<SendPort> _ready;
  final Map<int, Completer<Object?>> _pending = {};
  int _nextId = 1;
  bool _disposed = false;
  int? schemaFieldCount;
  SendPort? _requestPort;

  static Future<MecabWorker> spawn() async {
    final initPort = ReceivePort();
    final ready = Completer<SendPort>();
    final isolate = await Isolate.spawn(
      _workerMain,
      initPort.sendPort,
      debugName: 'touitsu-mecab',
    );
    final worker = MecabWorker._(isolate, initPort, ready);
    worker._initPort.listen((message) {
      if (message is SendPort) {
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is Map) {
        worker._handleMessage(message);
      }
    });
    return worker;
  }

  Future<void> init(String unidicDir) async {
    final requests = await _ready.future;
    _requestPort = requests;
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    requests.send({'id': id, 'method': 'init', 'dir': unidicDir});
    final result = await completer.future.timeout(const Duration(seconds: 30));
    if (result is Map) {
      schemaFieldCount = result['schema'] as int?;
    }
  }

  Future<List<Morpheme>> tokenize(String text) async {
    if (_disposed) throw StateError('MecabWorker disposed');
    final port = _requestPort ?? await _ready.future;
    _requestPort = port;
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    port.send({'id': id, 'method': 'tokenize', 'text': text});
    final result = await completer.future.timeout(const Duration(seconds: 20));
    if (result is! List) return const [];
    return [
      for (final item in result)
        if (item is Map) _morphemeFromMap(item),
    ];
  }

  List<String> shortUnits(List<Morpheme> tokens) => [
        for (final token in tokens)
          if (token.surface.trim().isNotEmpty) token.surface,
      ];

  String? readingFor(Morpheme token) {
    if ((token.pron ?? '').isEmpty &&
        (token.lForm ?? '').isEmpty &&
        token.surface.isEmpty) {
      return null;
    }
    return token.pron ?? token.lForm ?? token.surface;
  }

  void _handleMessage(Map message) {
    final id = message['id'];
    if (id is! int) return;
    final completer = _pending.remove(id);
    if (completer == null) return;
    if (message['ok'] == true) {
      completer.complete(message['result']);
    } else {
      completer.completeError(StateError('${message['error']}'));
    }
  }

  static Morpheme _morphemeFromMap(Map map) {
    String str(Object? value) => value == null ? '' : value.toString();
    return Morpheme(
      surface: str(map['surface']),
      lemma: str(map['lemma']),
      pos1: str(map['pos1']),
      pos2: str(map['pos2']),
      cType: str(map['cType']),
      cForm: str(map['cForm']),
      pron: map['pron'] as String?,
      kana: map['kana'] as String?,
      pronBase: map['pronBase'] as String?,
      kanaBase: map['kanaBase'] as String?,
      nucleus: map['nucleus'] as int?,
      accent: map['accent'] as String?,
      punct: map['punct'] == true,
      lForm: map['lForm'] as String?,
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _initPort.close();
    _isolate.kill(priority: Isolate.immediate);
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('MecabWorker disposed'));
      }
    }
    _pending.clear();
  }
}

void _workerMain(SendPort initPort) {
  final requests = ReceivePort();
  initPort.send(requests.sendPort);
  MecabTokenizer? tokenizer;
  requests.listen((message) {
    if (message is! Map) return;
    final id = message['id'];
    try {
      switch (message['method']) {
        case 'init':
          tokenizer = MecabTokenizer.open(message['dir'] as String);
          initPort.send({
            'id': id,
            'ok': true,
            'result': {'schema': tokenizer!.schema.fieldCount},
          });
          break;
        case 'tokenize':
          final current = tokenizer;
          if (current == null) throw StateError('MeCab 尚未初始化');
          final tokens = current.tokenize(message['text'] as String);
          initPort.send({
            'id': id,
            'ok': true,
            'result': [for (final token in tokens) _morphemeToMap(token)],
          });
          break;
        default:
          initPort.send({
            'id': id,
            'ok': false,
            'error': 'unknown method ${message['method']}',
          });
          break;
      }
    } catch (error) {
      initPort.send({'id': id, 'ok': false, 'error': '$error'});
    }
  });
}

Map<String, Object?> _morphemeToMap(Morpheme token) => {
      'surface': token.surface,
      'lemma': token.lemma,
      'pos1': token.pos1,
      'pos2': token.pos2,
      'cType': token.cType,
      'cForm': token.cForm,
      'pron': token.pron,
      'kana': token.kana,
      'pronBase': token.pronBase,
      'kanaBase': token.kanaBase,
      'nucleus': token.nucleus,
      'accent': token.accent,
      'punct': token.punct,
      'lForm': token.lForm,
    };
