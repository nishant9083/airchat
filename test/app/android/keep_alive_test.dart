import 'package:airchat/app/android/keep_alive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeKeepAlive implements KeepAlive {
  final calls = <String>[];
  bool failNextStart = false;

  @override
  Future<void> start(String text) async {
    if (failNextStart) {
      failNextStart = false;
      throw StateError('not allowed');
    }
    calls.add('start:$text');
  }

  @override
  Future<void> update(String text) async => calls.add('update:$text');

  @override
  Future<void> stop() async => calls.add('stop');
}

void main() {
  late _FakeKeepAlive fake;
  late ValueNotifier<bool> enabled;
  late ValueNotifier<int> count;
  late KeepAliveController controller;

  setUp(() {
    fake = _FakeKeepAlive();
    enabled = ValueNotifier(true);
    count = ValueNotifier(0);
    controller = KeepAliveController(
      keepAlive: fake,
      enabled: enabled,
      connectedCount: count,
    );
  });

  tearDown(() => controller.dispose());

  test('starts when enabled, with the idle text', () async {
    controller.start();
    await controller.settled;
    expect(fake.calls, ['start:${KeepAliveController.textFor(0)}']);
    expect(controller.running, isTrue);
  });

  test('does not start when disabled, and starts when turned on', () async {
    enabled.value = false;
    controller.start();
    await controller.settled;
    expect(fake.calls, isEmpty);
    enabled.value = true;
    await controller.settled;
    expect(fake.calls, ['start:${KeepAliveController.textFor(0)}']);
  });

  test('updates the text as devices connect, only on change', () async {
    controller.start();
    await controller.settled;
    for (final n in [1, 1, 3]) {
      count.value = n;
      await controller.settled;
    }
    expect(fake.calls, [
      'start:${KeepAliveController.textFor(0)}',
      'update:Connected to 1 device',
      'update:Connected to 3 devices',
    ]);
  });

  test('rapid changes collapse to the latest state', () async {
    controller.start();
    enabled
      ..value = false
      ..value = true
      ..value = false;
    count.value = 4;
    await controller.settled;
    expect(fake.calls, isEmpty);
    expect(controller.running, isFalse);
  });

  test('never starts twice without a stop in between', () async {
    controller.start();
    for (final v in [false, true, true, false, true]) {
      enabled.value = v;
      await controller.settled;
    }
    var running = false;
    for (final c in fake.calls) {
      if (c.startsWith('start')) {
        expect(running, isFalse, reason: 'started twice: ${fake.calls}');
        running = true;
      } else if (c == 'stop') {
        running = false;
      }
    }
    expect(controller.running, isTrue);
  });

  test('a failed start is retried on the next change', () async {
    fake.failNextStart = true;
    controller.start();
    await controller.settled;
    expect(controller.running, isFalse);
    count.value = 2;
    await controller.settled;
    expect(fake.calls, ['start:Connected to 2 devices']);
    expect(controller.running, isTrue);
  });

  test('stops listening after dispose', () async {
    controller
      ..start()
      ..dispose();
    await controller.settled;
    final before = List.of(fake.calls);
    count.value = 5;
    enabled.value = false;
    await controller.settled;
    expect(fake.calls, before);
  });
}
