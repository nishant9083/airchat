import 'dart:async';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/transport/connection_log.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/peer_address_book.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_peer.dart';

/// The server's self-check, the handshake time limit, the connection log
/// and "try now". See docs/transport/overview.md.
void main() {
  late LanConnectionService service;
  late Directory filesDir;

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('airchat_health_');
    service = LanConnectionService()
      ..userId = 'local-user'
      ..name = 'Local'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => filesDir.path)
      ..identity = await DeviceIdentity.generate()
      ..trust = MemoryPeerTrust()
      ..selfCheckTimeout = const Duration(milliseconds: 500);
  });

  tearDown(() async {
    await service.stopServer();
    await filesDir.delete(recursive: true);
  });

  List<String> logged(ConnectionEvent event) => [
    for (final e in service.connectionLog.entries.value)
      if (e.event == event) e.text,
  ];

  group('self-check', () {
    test('a running server answers its own test connection', () async {
      await service.startServer();
      expect(service.serverStatus.value, ServerStatus.listening);
      expect(await service.checkServerNow(), ServerStatus.listening);
      expect(logged(ConnectionEvent.server), isEmpty);
    });

    test('a server that accepts without answering is restarted', () async {
      await service.startServer();
      service.debugStallServer(); // the port accepts, AirChat doesn't answer

      expect(await service.checkServerNow(), ServerStatus.listening);
      expect(logged(ConnectionEvent.server), [
        contains("AirChat didn't answer; restarting"),
        'Server restarted; answering',
      ]);
      // And it really answers peers again.
      final peer = await FakePeer.connectV2(
        service.tcpPort,
        'after-restart',
        await DeviceIdentity.generate(),
      );
      await waitForConnected(service, 'after-restart');
      await peer.close();
    });

    test('a port that is taken is reported, and retried', () async {
      final blocker = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        service.tcpPort,
      );
      await service.startServer();
      expect(service.serverStatus.value, ServerStatus.notListening);
      expect(logged(ConnectionEvent.server).single, contains("couldn't be"));

      await blocker.close();
      expect(await service.checkServerNow(), ServerStatus.listening);
      expect(
        logged(ConnectionEvent.server).last,
        'Receiving connections again',
      );
    });

    test('nothing is checked before the server is started', () async {
      expect(await service.checkServerNow(), ServerStatus.stopped);
    });
  });

  test('a connection that never finishes its handshake is closed', () async {
    service.handshakeTimeout = const Duration(milliseconds: 200);
    await service.startServer();
    final silent = await Socket.connect(
      InternetAddress.loopbackIPv4,
      service.tcpPort,
    );
    // The service sends its greeting, then gives up on us.
    await silent.drain<void>().timeout(const Duration(seconds: 3));
    silent.destroy();
  });

  group('log', () {
    test('connected and dropped, with the peer', () async {
      await service.startServer();
      final peer = await FakePeer.connectV2(
        service.tcpPort,
        'bob',
        await DeviceIdentity.generate(),
        announcePort: 4321,
      );
      await waitForConnected(service, 'bob');
      await peer.close();
      await waitUntil(
        () => logged(ConnectionEvent.dropped).isNotEmpty,
        'drop not logged',
      );
      expect(
        service.connectionLog.forPeer('bob').map((e) => e.event).toList(),
        [ConnectionEvent.dropped, ConnectionEvent.connected],
      );
      expect(logged(ConnectionEvent.connected).single, contains('Fake'));
    });

    test('a typed address nobody answers at', () async {
      final port = await freePort();
      await expectLater(
        service.connectToAddress('127.0.0.1', port),
        throwsA(isA<SocketException>()),
      );
      expect(
        logged(ConnectionEvent.failed).single,
        startsWith('Nobody answered at 127.0.0.1:$port'),
      );
    });

    test('a typed address that accepts but never answers', () async {
      final mute = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(mute.close);
      final held = <Socket>[];
      mute.listen(held.add);
      await expectLater(
        service.connectToAddress(
          '127.0.0.1',
          mute.port,
          timeout: const Duration(milliseconds: 300),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(
        logged(ConnectionEvent.failed).single,
        contains("accepted the connection but AirChat there didn't answer"),
      );
      for (final s in held) {
        s.destroy();
      }
    });
  });

  test(
    'connectNow dials a remembered address even without auto-connect',
    () async {
      final remote = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(remote.close);
      final accepted = remote.first;
      final book = MemoryPeerAddressBook();
      await book.remember(
        'far',
        host: '127.0.0.1',
        port: remote.port,
        source: AddressSource.dialed,
      );
      service
        ..addressBook = book
        ..connectNow('far');
      final socket = await accepted.timeout(const Duration(seconds: 5));
      socket.destroy();
    },
  );
}
