import 'dart:async';

/// Serializes memory/CPU-heavy maintenance work (key indexes, content FTS,
/// readings, coverage and the recommendation pool).
///
/// These jobs each parse a large MDX and/or build a SQLite database. Running
/// two of them at once on a tablet multiplied peak memory and let two isolates
/// race to rebuild the same key index, which showed up as a process kill while
/// the user was also querying.
class MaintenanceGate {
  Future<void> _tail = Future<void>.value();
  int _active = 0;
  int _queued = 0;

  bool get busy => _active > 0 || _queued > 0;
  bool get running => _active > 0;
  int get queued => _queued;

  Future<void> run(Future<void> Function() task) {
    _queued++;
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return previous.then((_) async {
      _queued--;
      _active++;
      try {
        await task();
      } finally {
        _active--;
        if (!done.isCompleted) done.complete();
      }
    });
  }
}
