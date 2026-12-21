import 'package:airchat/transport/lan/reconnect_backoff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late ReconnectBackoff backoff;

  setUp(() {
    now = DateTime(2026, 12, 20, 12);
    backoff = ReconnectBackoff(clock: () => now);
  });

  /// Seconds until [peerId] is due again.
  int wait(String peerId) =>
      backoff.nextAttempt(peerId)!.difference(now).inSeconds;

  test('a peer never tried is due', () {
    expect(backoff.isDue('a'), isTrue);
    expect(backoff.nextAttempt('a'), isNull);
  });

  test('waits grow 5 s, 15 s, 30 s, then stay at 60 s', () {
    final waits = <int>[];
    for (var i = 0; i < 6; i++) {
      backoff.attempted('a');
      waits.add(wait('a'));
      expect(backoff.isDue('a'), isFalse);
      now = backoff.nextAttempt('a')!;
      expect(backoff.isDue('a'), isTrue);
    }
    expect(waits, [5, 15, 30, 60, 60, 60]);
  });

  test('after an hour unreachable, every 5 minutes', () {
    backoff.attempted('a');
    now = now.add(const Duration(hours: 1));
    backoff.attempted('a');
    expect(wait('a'), 300);
  });

  test('reset makes it due and starts the steps over', () {
    backoff
      ..attempted('a')
      ..attempted('a')
      ..attempted('a');
    expect(wait('a'), 30);
    backoff.reset('a');
    expect(backoff.isDue('a'), isTrue);
    backoff.attempted('a');
    expect(wait('a'), 5);
  });

  test('resetAll resets every peer; succeeded forgets one', () {
    backoff
      ..attempted('a')
      ..attempted('b');
    backoff.resetAll();
    expect(backoff.isDue('a'), isTrue);
    expect(backoff.isDue('b'), isTrue);

    backoff
      ..attempted('a')
      ..succeeded('a');
    expect(backoff.nextAttempt('a'), isNull);
  });
}
