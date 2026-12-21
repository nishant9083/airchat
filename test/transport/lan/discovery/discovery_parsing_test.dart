import 'dart:convert';
import 'dart:io';

import 'package:airchat/transport/lan/discovery/mdns_discovery.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/discovery/udp_discovery.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> packet(Map<String, Object?> m) => utf8.encode(jsonEncode(m));

void main() {
  group('UDP packets', () {
    test('announce, goodbye, own and malformed packets', () {
      final announce = UdpDiscovery.parsePacket(
        packet({
          'type': 'discovery',
          'userId': 'bob',
          'name': 'Bob',
          'port': 40402,
        }),
        from: '10.0.0.2',
        ownUserId: 'me',
      );
      expect(announce!.$1, 'bob');
      expect(announce.$2!.host, '10.0.0.2');
      expect(announce.$2!.source, SightingSource.broadcast);

      expect(
        UdpDiscovery.parsePacket(
          packet({'type': 'off', 'userId': 'bob'}),
          from: 'x',
        ),
        ('bob', null),
      );
      expect(
        UdpDiscovery.parsePacket(
          packet({
            'type': 'discovery',
            'userId': 'me',
            'name': 'Me',
            'port': 1,
          }),
          from: 'x',
          ownUserId: 'me',
        ),
        isNull,
      );
      for (final bad in [
        utf8.encode('not json'),
        packet({'type': 'discovery', 'userId': 'b', 'name': 'B'}),
        packet({
          'type': 'discovery',
          'userId': 'b',
          'name': 'B',
          'port': 70000,
        }),
        packet({'type': 'discovery', 'userId': 5, 'name': 'B', 'port': 1}),
        utf8.encode('[1,2]'),
      ]) {
        expect(UdpDiscovery.parsePacket(bad, from: 'x'), isNull);
      }
    });

    test('a running discovery hears announces and goodbyes', () async {
      final probe = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = probe.port;
      probe.close();
      final udp = UdpDiscovery(
        port: port,
        interval: const Duration(hours: 1),
        targets: () async => [InternetAddress.loopbackIPv4],
      );
      await udp.start(
        const Announcement(userId: 'me', name: 'Me', tcpPort: 40402),
      );
      final sighting = udp.sightings.first;
      final departure = udp.departures.first;

      final sender = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      sender.send(
        packet({
          'type': 'discovery',
          'userId': 'bob',
          'name': 'Bob',
          'port': 5000,
        }),
        InternetAddress.loopbackIPv4,
        port,
      );
      final s = await sighting.timeout(const Duration(seconds: 5));
      expect((s.userId, s.host, s.port), ('bob', '127.0.0.1', 5000));

      sender.send(
        packet({'type': 'off', 'userId': 'bob'}),
        InternetAddress.loopbackIPv4,
        port,
      );
      expect(await departure.timeout(const Duration(seconds: 5)), 'bob');
      sender.close();
      await udp.stop();
    });
  });

  group('probes', () {
    test('probe and here are sightings from a probe', () {
      for (final type in ['probe', 'here']) {
        final (_, s) = UdpDiscovery.parsePacket(
          packet({'type': type, 'userId': 'bob', 'name': 'Bob', 'port': 7}),
          from: '10.20.1.7',
        )!;
        expect(
          (s!.host, s.port, s.source),
          ('10.20.1.7', 7, SightingSource.probe),
        );
      }
      expect(UdpDiscovery.packetType(packet({'type': 'probe'})), 'probe');
      expect(UdpDiscovery.packetType([1, 2, 3]), isNull);
    });

    test('a running discovery answers a probe to the sender alone', () async {
      final free = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = free.port;
      free.close();
      final udp = UdpDiscovery(
        port: port,
        interval: const Duration(hours: 1),
        targets: () async => const [],
      );
      await udp.start(
        const Announcement(userId: 'me', name: 'Me', tcpPort: 40402),
      );
      addTearDown(udp.stop);
      final heard = udp.sightings.first;

      final asker = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(asker.close);
      final answers = asker
          .where((e) => e == RawSocketEvent.read)
          .map((_) => asker.receive())
          .where((d) => d != null)
          .map((d) => jsonDecode(utf8.decode(d!.data)) as Map)
          .first;
      asker.send(
        packet({'type': 'probe', 'userId': 'bob', 'name': 'Bob', 'port': 5000}),
        InternetAddress.loopbackIPv4,
        port,
      );
      final answer = await answers.timeout(const Duration(seconds: 5));
      expect(answer, {
        'type': 'here',
        'userId': 'me',
        'name': 'Me',
        'port': 40402,
      });
      // The prober is listed too: it told its port.
      final s = await heard.timeout(const Duration(seconds: 5));
      expect((s.userId, s.port, s.source), ('bob', 5000, SightingSource.probe));
    });

    test('probe() sends nothing while discovery is stopped', () {
      expect(UdpDiscovery().probe(InternetAddress.loopbackIPv4), isFalse);
    });
  });

  group('mDNS services', () {
    test('address choice prefers routable IPv4', () {
      expect(
        MdnsDiscovery.pickAddress([
          'fe80::1',
          '169.254.3.3',
          '2001:db8::5',
          '192.168.1.7',
        ]),
        '192.168.1.7',
      );
      expect(
        MdnsDiscovery.pickAddress(['fe80::1', '2001:db8::5']),
        '2001:db8::5',
      );
      expect(MdnsDiscovery.pickAddress(['fe80::1', 'garbage']), isNull);
    });

    test('resolved service becomes a sighting; own and unusable ignored', () {
      final s = MdnsDiscovery.sightingFrom(
        name: 'bob-id',
        port: 40402,
        hostAddresses: ['192.168.1.7'],
        attributes: {'id': 'bob-id', 'name': 'Bob'},
        ownUserId: 'me',
      )!;
      expect((s.userId, s.name, s.host), ('bob-id', 'Bob', '192.168.1.7'));
      expect(s.source, SightingSource.mdns);

      expect(
        MdnsDiscovery.sightingFrom(
          name: 'me',
          port: 1,
          hostAddresses: ['1.2.3.4'],
          attributes: const {},
          ownUserId: 'me',
        ),
        isNull,
      );
      expect(
        MdnsDiscovery.sightingFrom(
          name: 'x',
          port: 1,
          hostAddresses: const [],
          attributes: const {},
        ),
        isNull,
      );
    });
  });

  test('broadcast targets include the limited broadcast address', () async {
    final targets = await broadcastTargets();
    expect(targets.map((t) => t.address), contains('255.255.255.255'));
  });
}
