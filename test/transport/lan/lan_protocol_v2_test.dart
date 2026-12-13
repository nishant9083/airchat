import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_peer.dart';

/// Protocol v2: signed handshake, trust on first use, receipts, keepalive
/// and auto-reconnect. See docs/transport/protocol.md.
void main() {
  late LanConnectionService service;
  late Directory filesDir;
  var peerCount = 0;

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('airchat_v2_');
    service = LanConnectionService()
      ..userId = 'local-user'
      ..name = 'Local'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => filesDir.path)
      ..identity = await DeviceIdentity.generate()
      ..trust = MemoryPeerTrust();
    await service.startServer();
  });

  tearDown(() async {
    await service.stopServer();
    await filesDir.delete(recursive: true);
  });

  String nextId() => 'v2-peer-${peerCount++}';

  test('signed handshake: both sides verify and agree on v2', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    expect(peer.serverSignatureValid, isTrue);
    expect(peer.serverIdentityKey, service.identity!.publicKey);
    expect(service.protocolOf(id), 2);

    final received = service.messageEventStream.first;
    peer.socket.add(await peer.chatFrame({'message': 'over v2'}));
    expect((await received)['message'], 'over v2');
    await peer.close();
  });

  test('a replayed message is dropped and ends the connection', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    final received = <Map<String, dynamic>>[];
    final sub = service.messageEventStream.listen(received.add);
    addTearDown(sub.cancel);

    // Someone on the path records a frame and sends it again.
    final frame = await peer.chatFrame({'message': 'pay Bob 5'});
    peer.socket
      ..add(frame)
      ..add(frame);
    await peer.closedByServer();
    expect(received.map((m) => m['message']), ['pay Bob 5']);
    expect(service.connectedPeerIds.value, isNot(contains(id)));
  });

  test('v2 is ready only after both sides confirm (READY)', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
      sendReady: false,
    );
    // The service accepted us and says so...
    expect(
      await peer.frames.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    expect(peer.frames.current.type, FrameType.ready);
    // ...but isn't connected until we confirm too.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(service.connectedPeerIds.value, isNot(contains(id)));

    // Messages before READY are a protocol violation.
    peer.socket.add(await peer.chatFrame({'message': 'too early'}));
    await peer.closedByServer();
    expect(service.connectedPeerIds.value, isNot(contains(id)));
  });

  test('a READY that does not decrypt is refused', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
      sendReady: false,
    );
    peer.send(
      FrameType.ready,
      utf8.encode(
        jsonEncode({
          'seq': 0,
          'nonce': base64Encode(List.filled(12, 0)),
          'ct': base64Encode([1, 2, 3]),
          'mac': base64Encode(List.filled(16, 0)),
        }),
      ),
    );
    await peer.closedByServer();
    expect(service.connectedPeerIds.value, isNot(contains(id)));
  });

  test('a forged handshake signature is refused', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
      forgeSignature: true,
    );
    await peer.closedByServer();
    expect(service.connectedPeerIds.value, isNot(contains(id)));
  });

  test('a changed identity key is refused (trust on first use)', () async {
    final id = nextId();
    final first = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    await first.close();
    await waitUntil(
      () => !service.connectedPeerIds.value.contains(id),
      'first connection still listed',
    );

    final impostor = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await impostor.closedByServer();
    expect(service.connectedPeerIds.value, isNot(contains(id)));
  });

  test('falling back to v1 after using v2 is refused (downgrade)', () async {
    final id = nextId();
    final v2 = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    await v2.close();
    await waitUntil(
      () => !service.connectedPeerIds.value.contains(id),
      'v2 connection still listed',
    );

    final v1 = await FakePeer.connect(service.tcpPort, id);
    await v1.closedByServer();
    expect(service.connectedPeerIds.value, isNot(contains(id)));
  });

  test('a v1 peer still connects to a v2 device', () async {
    final id = nextId();
    final v1 = await FakePeer.connect(service.tcpPort, id);
    await waitForConnected(service, id);
    expect(service.protocolOf(id), 1);
    // No receipts are sent to a v1 peer.
    await service.sendReceipt(id, 'delivered', ['x']);
    await service.sendMessage(
      'm',
      LanPeer(userId: id, name: 'Fake', ip: '127.0.0.1', port: 0),
      'plain',
      null,
    );
    expect((await v1.decryptChat(await v1.next()))['message'], 'plain');
    await v1.close();
  });

  test('a second CONN_INIT cannot rebind the connection', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    peer.send(
      FrameType.connInit,
      utf8.encode(jsonEncode({'userId': 'someone-else'})),
    );
    await peer.closedByServer();
    expect(service.connectedPeerIds.value, isNot(contains('someone-else')));
  });

  test('receipts go to the receipt stream, both ways', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);

    final receipt = service.receiptEventStream.first;
    var leaked = false;
    final sub = service.messageEventStream.listen((_) => leaked = true);
    peer.socket.add(
      await peer.chatFrame({
        'type': 'receipt',
        'from': 'spoofed',
        'status': 'read',
        'ids': ['a', 'b'],
      }),
    );
    final got = await receipt;
    expect(got['from'], id);
    expect(got['ids'], ['a', 'b']);
    await sub.cancel();
    expect(leaked, isFalse);

    await service.sendReceipt(id, 'delivered', ['m1']);
    final out = await peer.decryptChat(await peer.next());
    expect(out['type'], 'receipt');
    expect(out['status'], 'delivered');
    expect(out['ids'], ['m1']);
    await peer.close();
  });

  test('a ping is answered with a pong', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    peer.send(FrameType.ping, const []);
    expect((await peer.next()).type, FrameType.pong);
    await peer.close();
  });

  test('a silent peer is pinged, then dropped', () async {
    service
      ..keepAliveInterval = const Duration(milliseconds: 50)
      ..keepAliveTimeout = const Duration(milliseconds: 200);
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, id);
    expect((await peer.next()).type, FrameType.ping);
    // Never answer: the service gives up after the timeout.
    await peer.closedByServer();
    await waitUntil(
      () => !service.connectedPeerIds.value.contains(id),
      'silent peer still listed',
    );
  });

  test(
    'connect by address: completes with the id and lists the peer',
    () async {
      final remote = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = remote.first;
      final connecting = service.connectToAddress('127.0.0.1', remote.port);
      final peer = await FakePeer.handshakeV2(
        await accepted,
        'typed-peer',
        await DeviceIdentity.generate(),
      );
      expect(await connecting, 'typed-peer');
      final listed = service.discoveredPeers.value.singleWhere(
        (p) => p.userId == 'typed-peer',
      );
      expect(listed.name, 'Fake');
      expect(listed.port, remote.port);
      await peer.close();
      await remote.close();
    },
  );

  test('connect by address fails cleanly when nobody answers', () async {
    final port = await freePort();
    await expectLater(
      service.connectToAddress('127.0.0.1', port),
      throwsA(isA<SocketException>()),
    );
  });

  test('connect by address fails when the handshake is refused', () async {
    final remote = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = remote.first;
    final connecting = service.connectToAddress('127.0.0.1', remote.port);
    final peer = await FakePeer.handshakeV2(
      await accepted,
      'forger',
      await DeviceIdentity.generate(),
      forgeSignature: true,
    );
    await expectLater(connecting, throwsA(isA<StateError>()));
    await peer.close();
    await remote.close();
  });

  test('an incoming v2 peer is listed at the port it announces', () async {
    final id = nextId();
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      await DeviceIdentity.generate(),
      announcePort: 4321,
    );
    await waitForConnected(service, id);
    final listed = service.discoveredPeers.value.singleWhere(
      (p) => p.userId == id,
    );
    expect((listed.ip, listed.port), ('127.0.0.1', 4321));
    await peer.close();
  });

  test('a wanted peer that left is retried at its last address', () async {
    final remote = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = remote.first;
    service.directory
      ..add(
        PeerSighting(
          userId: 'gone-peer',
          name: 'Gone',
          host: '127.0.0.1',
          port: remote.port,
          source: SightingSource.broadcast,
        ),
      )
      ..remove('gone-peer');
    expect(service.directory.find('gone-peer'), isNull);
    service.setWanted('gone-peer', wanted: true);
    final socket = await accepted.timeout(const Duration(seconds: 5));
    socket.destroy();
    service.setWanted('gone-peer', wanted: false);
    await remote.close();
  });

  test('a discovered peer is connected to once it is wanted', () async {
    final remote = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = remote.first;
    service.directory.add(
      PeerSighting(
        userId: 'far-peer',
        name: 'Far',
        host: '127.0.0.1',
        port: remote.port,
        source: SightingSource.broadcast,
      ),
    );
    service.setWanted('far-peer', wanted: true);
    final socket = await accepted.timeout(const Duration(seconds: 5));
    socket.destroy();
    await remote.close();
  });
}
