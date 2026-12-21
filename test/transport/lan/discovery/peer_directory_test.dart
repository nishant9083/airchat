import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var now = DateTime(2026, 1, 1);
  late PeerDirectory dir;

  PeerSighting seen(
    String id, {
    String name = 'Bob',
    String host = '10.0.0.2',
    int port = 40402,
    SightingSource source = SightingSource.broadcast,
  }) => PeerSighting(
    userId: id,
    name: name,
    host: host,
    port: port,
    source: source,
  );

  setUp(() {
    now = DateTime(2026, 1, 1);
    dir = PeerDirectory(
      staleAfter: const Duration(seconds: 10),
      clock: () => now,
    );
  });

  tearDown(() => dir.clear());

  test('one entry per device across sources and interfaces', () {
    expect(dir.add(seen('b')), isTrue);
    expect(dir.add(seen('b')), isFalse, reason: 'nothing changed');
    expect(
      dir.add(seen('b', host: '192.168.1.5', source: SightingSource.mdns)),
      isTrue,
    );
    expect(dir.peers.value.single.ip, '192.168.1.5');
    expect(dir.add(seen('b', name: 'Bobby', host: '192.168.1.5')), isTrue);
    expect(dir.peers.value.single.name, 'Bobby');
  });

  test('timed sightings expire; direct ones do not', () {
    dir
      ..add(seen('timed'))
      ..add(seen('direct', name: 'Dee', source: SightingSource.direct));
    now = now.add(const Duration(seconds: 11));
    dir.sweep();
    expect(dir.peers.value.map((p) => p.userId), ['direct']);
  });

  test('devices found by a probe stay listed longer', () {
    dir = PeerDirectory(
      staleAfter: const Duration(seconds: 10),
      probeStaleAfter: const Duration(minutes: 2),
      clock: () => now,
    )..add(seen('p', source: SightingSource.probe));
    now = now.add(const Duration(seconds: 90));
    dir.sweep();
    expect(dir.find('p'), isNotNull);
    now = now.add(const Duration(seconds: 31));
    dir.sweep();
    expect(dir.find('p'), isNull);
  });

  test('a direct entry starts expiring when its connection closes', () {
    dir.add(seen('d', source: SightingSource.direct));
    dir.expireDirect('d');
    now = now.add(const Duration(seconds: 5));
    dir.sweep();
    expect(dir.find('d'), isNotNull);
    now = now.add(const Duration(seconds: 6));
    dir.sweep();
    expect(dir.find('d'), isNull);
  });

  test('a fresh sighting keeps a peer alive', () {
    dir.add(seen('b'));
    now = now.add(const Duration(seconds: 8));
    dir.add(seen('b'));
    now = now.add(const Duration(seconds: 8));
    dir.sweep();
    expect(dir.find('b'), isNotNull);
  });

  test('removed and expired peers keep a last known address', () {
    dir.add(seen('b', host: '10.0.0.9', port: 5000));
    dir.remove('b');
    expect(dir.find('b'), isNull);
    expect(dir.lastKnown('b')!.ip, '10.0.0.9');
    expect(dir.lastKnown('b')!.port, 5000);
  });

  test('peers are sorted by name, case-insensitively', () {
    dir
      ..add(seen('1', name: 'carol'))
      ..add(seen('2', name: 'Alice'))
      ..add(seen('3', name: 'bob'));
    expect(dir.peers.value.map((p) => p.name), ['Alice', 'bob', 'carol']);
  });
}
