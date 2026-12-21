import 'dart:async';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/transport/lan/discovery/address_range.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/peer_address_book.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_peer.dart';

/// "Scan network range" and looking for contacts in the blocks they were
/// last seen in. See docs/transport/discovery.md#scanning.
void main() {
  late LanConnectionService service;
  late MemoryPeerAddressBook book;
  late Directory filesDir;
  late List<String> probed;
  late bool enabled;

  /// What answers a probe: host → (userId, name, tcp port).
  late Map<String, (String, String, int)> answers;

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('airchat_probe_');
    book = MemoryPeerAddressBook();
    probed = [];
    answers = {};
    enabled = true;
    service = LanConnectionService()
      ..userId = 'local-user'
      ..name = 'Local'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => filesDir.path)
      ..identity = await DeviceIdentity.generate()
      ..trust = MemoryPeerTrust()
      ..addressBook = book
      ..listAddresses = (() async => ['192.168.0.115'])
      ..probeAvailable = (() => true)
      ..autoProbeEnabled = (() => enabled)
      ..probeGap = Duration.zero
      ..autoProbeGap = Duration.zero
      ..probeReplyWait = const Duration(milliseconds: 50)
      ..autoProbeDelay = const Duration(hours: 1);
    service.sendProbe = (address) {
      probed.add(address.address);
      if (answers[address.address] case (final id, final name, final port)) {
        scheduleMicrotask(
          () => service.debugSighting(
            PeerSighting(
              userId: id,
              name: name,
              host: address.address,
              port: port,
              source: SightingSource.probe,
            ),
          ),
        );
      }
      return true;
    };
    await service.startServer();
  });

  tearDown(() async {
    await service.stopReconnectingOnly();
    await service.stopServer();
    await filesDir.delete(recursive: true);
  });

  test('a scan probes every address but this device\'s own, and lists '
      'who answered', () async {
    answers['192.168.0.40'] = ('bob', 'Bob', 40402);
    await service.scanRange(AddressRange.parse('192.168.0.0/24'));
    expect(probed, hasLength(253));
    expect(probed, isNot(contains('192.168.0.115')));
    final scan = service.scan.value!;
    expect((scan.done, scan.sent, scan.total), (true, 253, 253));
    expect(scan.found, {'bob': 'Bob'});
    expect(service.discoveredPeers.value.map((p) => (p.userId, p.ip)), [
      ('bob', '192.168.0.40'),
    ]);
    expect(
      service.connectionLog.entries.value.last.text,
      contains('found Bob'),
    );
  });

  test('a scan can be stopped', () async {
    service.probeGap = const Duration(milliseconds: 5);
    final running = service.scanRange(AddressRange.parse('10.0.0.0/22'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    service.cancelScan();
    await running;
    final scan = service.scan.value!;
    expect((scan.done, scan.cancelled), (true, true));
    expect(probed.length, lessThan(1022));
  });

  test('a scan needs discovery on', () async {
    service.probeAvailable = () => false;
    await expectLater(
      service.scanRange(AddressRange.parse('10.0.0.0/24')),
      throwsStateError,
    );
    expect(probed, isEmpty);
  });

  test('a missing contact is looked for in the block it was last seen in, '
      'and tried where it answers', () async {
    await book.remember(
      'far',
      host: '10.5.6.7',
      port: 40402,
      source: AddressSource.dialed,
    );
    book.setAutoConnect('far', on: true);
    service.dialTimeout = const Duration(milliseconds: 50);
    await service.startReconnectingOnly();
    // It got a new address in the same block.
    answers['10.5.6.99'] = ('far', 'Far', 40402);
    probed.clear();

    await service.autoProbeNow();
    expect(probed.first, '10.5.6.1');
    expect(probed.last, '10.5.6.99', reason: 'stops once it answered');
    expect(
      service.connectionLog.entries.value.map((e) => e.text),
      contains('Looking for far in 10.5.6.0/24'),
    );
    expect(
      service.connectionLog.forPeer('far').map((e) => e.text),
      contains('Found Far at 10.5.6.99 by probing'),
    );
    expect((await service.candidateAddresses('far')).first, (
      '10.5.6.99',
      40402,
    ));
  });

  test('each block is probed at most once per interval; own blocks and '
      'connected contacts never', () async {
    await book.remember(
      'far',
      host: '10.5.6.7',
      port: 40402,
      source: AddressSource.dialed,
    );
    await book.remember(
      'near',
      host: '192.168.0.9', // this device's own block: broadcast covers it
      port: 40402,
      source: AddressSource.dialed,
    );
    book
      ..setAutoConnect('far', on: true)
      ..setAutoConnect('near', on: true);
    service.dialTimeout = const Duration(milliseconds: 50);
    await service.startReconnectingOnly();
    probed.clear();

    await service.autoProbeNow();
    expect(probed, hasLength(254));
    expect(probed.every((h) => h.startsWith('10.5.6.')), isTrue);

    probed.clear();
    await service.autoProbeNow();
    expect(probed, isEmpty, reason: 'probed this interval already');
  });

  test('nothing is probed with the setting off', () async {
    await book.remember(
      'far',
      host: '10.5.6.7',
      port: 40402,
      source: AddressSource.dialed,
    );
    book.setAutoConnect('far', on: true);
    service.dialTimeout = const Duration(milliseconds: 50);
    enabled = false;
    await service.startReconnectingOnly();
    probed.clear();
    await service.autoProbeNow();
    expect(probed, isEmpty);
  });
}
