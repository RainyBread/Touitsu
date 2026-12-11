import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/jobs/maintenance_gate.dart';

void main() {
  test('maintenance tasks run one at a time in submission order', () async {
    final gate = MaintenanceGate();
    final events = <String>[];
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();

    final first = gate.run(() async {
      events.add('first:start');
      firstStarted.complete();
      await releaseFirst.future;
      events.add('first:end');
    });
    final second = gate.run(() async {
      events.add('second');
    });

    await firstStarted.future;
    expect(gate.busy, isTrue);
    expect(gate.running, isTrue);
    expect(events, ['first:start']);

    releaseFirst.complete();
    await Future.wait([first, second]);
    expect(events, ['first:start', 'first:end', 'second']);
    expect(gate.busy, isFalse);
  });

  test('a failing task still releases the gate', () async {
    final gate = MaintenanceGate();
    await expectLater(
      gate.run(() async => throw StateError('boom')),
      throwsA(isA<StateError>()),
    );
    expect(gate.busy, isFalse);
    await gate.run(() async {});
    expect(gate.busy, isFalse);
  });
}
