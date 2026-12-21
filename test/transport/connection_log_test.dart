import 'package:airchat/transport/connection_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late ConnectionLog log;

  setUp(() {
    now = DateTime(2026, 12, 20, 21, 5, 9);
    log = ConnectionLog(capacity: 4, clock: () => now);
  });

  test('keeps the latest entries up to its capacity', () {
    for (var i = 1; i <= 6; i++) {
      log.add(ConnectionEvent.network, 'change $i');
    }
    expect(
      [for (final e in log.entries.value) e.text],
      ['change 3', 'change 4', 'change 5', 'change 6'],
    );
  });

  test('a failure repeated by retries is counted, not added again', () {
    log
      ..add(ConnectionEvent.failed, 'Could not reach Bob', peerId: 'bob')
      ..add(ConnectionEvent.network, 'Network changed');
    now = now.add(const Duration(minutes: 1));
    log.add(ConnectionEvent.failed, 'Could not reach Bob', peerId: 'bob');

    final entries = log.entries.value;
    expect(entries, hasLength(2));
    expect(entries.last.text, 'Could not reach Bob');
    expect(entries.last.repeat, 2);
    expect(entries.last.at, now);
    expect(entries.last.format(), endsWith('Could not reach Bob (×2)'));
  });

  test('forPeer gives that peer\'s latest first', () {
    log
      ..add(ConnectionEvent.connected, 'Connected to Bob', peerId: 'bob')
      ..add(ConnectionEvent.connected, 'Connected to Carol', peerId: 'carol')
      ..add(ConnectionEvent.dropped, 'Bob closed', peerId: 'bob');
    expect(
      [for (final e in log.forPeer('bob')) e.text],
      ['Bob closed', 'Connected to Bob'],
    );
    expect(log.forPeer('bob', limit: 1), hasLength(1));
  });

  test('export is one dated line per entry; clear empties it', () {
    log.add(ConnectionEvent.server, 'Server restarted; answering');
    expect(
      log.export(),
      '2026-12-20 21:05:09  server    Server restarted; answering',
    );
    log.clear();
    expect(log.entries.value, isEmpty);
    expect(log.export(), isEmpty);
  });
}
