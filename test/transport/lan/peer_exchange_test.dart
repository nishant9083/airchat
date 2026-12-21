import 'dart:async';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/peer_address_book.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_peer.dart';

/// Own addresses in CONN_INIT, NAT detection and peer exchange. See
/// docs/transport/protocol.md (4.9) and docs/transport/discovery.md.
void main() {
  late LanConnectionService service;
  late MemoryPeerAddressBook book;
  late Directory filesDir;
  final identities = <String, DeviceIdentity>{};

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('airchat_px_');
    book = MemoryPeerAddressBook();
    service = LanConnectionService()
      ..userId = 'local-user'
      ..name = 'Local'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => filesDir.path)
      ..identity = await DeviceIdentity.generate()
      ..trust = MemoryPeerTrust()
      ..addressBook = book
      ..listAddresses = (() async => ['127.0.0.1', '192.168.0.115']);
    await service.startServer();
  });

  tearDown(() async {
    await service.stopReconnectingOnly();
    await service.stopServer();
    await filesDir.delete(recursive: true);
  });

  Future<FakePeer> connect(
    String id, {
    int? port,
    List<String>? addrs,
    bool exchanges = false,
  }) async {
    final peer = await FakePeer.connectV2(
      service.tcpPort,
      id,
      identities[id] ??= await DeviceIdentity.generate(),
      announcePort: port,
      addrs: addrs,
      features: exchanges ? ['peers'] : null,
    );
    await waitForConnected(service, id);
    return peer;
  }

  /// The next peer-exchange message of [type] the service sends [peer].
  Future<Map<String, dynamic>> nextOf(FakePeer peer, String type) async {
    while (true) {
      final frame = await peer.next();
      if (frame.type != FrameType.chatMessage) continue;
      final message = await peer.decryptChat(frame);
      if (message['type'] == type) return message;
    }
  }

  Future<void> say(FakePeer peer, Map<String, dynamic> message) async =>
      peer.socket.add(await peer.chatFrame(message));

  test('CONN_INIT announces this device\'s addresses and features', () async {
    final peer = await connect('b');
    expect(peer.serverInit!['addrs'], ['127.0.0.1', '192.168.0.115']);
    expect(peer.serverInit!['features'], contains('peers'));
    await peer.close();
  });

  test('a peer connecting from an address it does not have is behind NAT, '
      'and that address is not remembered', () async {
    final peer = await connect('nat', port: 40402, addrs: ['10.9.9.9']);
    expect(service.natPeerIds.value, contains('nat'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await book.addresses('nat'), isEmpty);
    await peer.close();
  });

  test('a peer connecting from one of its own addresses is not NAT, and is '
      'remembered', () async {
    final peer = await connect('lan', port: 40402, addrs: ['127.0.0.1']);
    expect(service.natPeerIds.value, isNot(contains('lan')));
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while ((await book.addresses('lan')).isEmpty) {
      if (DateTime.now().isAfter(deadline)) fail('address not remembered');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await peer.close();
  });

  test('a peer that announces no addresses (older version) is not taken '
      'for NAT', () async {
    final peer = await connect('old', port: 40402);
    expect(service.natPeerIds.value, isEmpty);
    await peer.close();
  });

  test('peers_want is answered with where connected peers are', () async {
    final c = await connect('c', port: 41000, addrs: ['127.0.0.1', '10.0.0.7']);
    final b = await connect('b', exchanges: true);
    await say(b, {
      'type': 'peers_want',
      'ids': ['c', 'nobody'],
    });
    final reply = await nextOf(b, 'peers');
    expect(reply['peers'], [
      {
        'userId': 'c',
        'port': 41000,
        'addrs': ['127.0.0.1', '10.0.0.7'],
      },
    ]);
    await b.close();
    await c.close();
  });

  test('a NAT peer is passed on without the router\'s address', () async {
    final c = await connect('c', port: 41000, addrs: ['10.0.0.7']);
    final b = await connect('b', exchanges: true);
    await say(b, {
      'type': 'peers_want',
      'ids': ['c'],
    });
    final reply = await nextOf(b, 'peers');
    expect(((reply['peers'] as List).single as Map)['addrs'], ['10.0.0.7']);
    await b.close();
    await c.close();
  });

  test('a peer that connects later is pushed to whoever asked', () async {
    final b = await connect('b', exchanges: true);
    await say(b, {
      'type': 'peers_want',
      'ids': ['c'],
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final c = await connect('c', port: 41000, addrs: ['127.0.0.1']);
    final pushed = await nextOf(b, 'peers');
    expect(((pushed['peers'] as List).single as Map)['userId'], 'c');
    await b.close();
    await c.close();
  });

  test('peers_want is not sent to peers without the feature', () async {
    book.setAutoConnect('far', on: true);
    await service.startReconnectingOnly();
    final b = await connect('b');
    // Anything but READY would be a peer-exchange message.
    await expectLater(
      b.next().timeout(const Duration(milliseconds: 300)),
      throwsA(isA<TimeoutException>()),
    );
    await b.close();
  });

  test('a device it is looking for is asked about, and dialled at the '
      'address another peer reports', () async {
    final far = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(far.close);
    final accepts = StreamIterator(far);
    book.setAutoConnect('far', on: true);
    await service.startReconnectingOnly();

    final b = await connect('b', exchanges: true);
    final want = await nextOf(b, 'peers_want');
    expect(want['ids'], contains('far'));
    await say(b, {
      'type': 'peers',
      'peers': [
        {
          'userId': 'far',
          'port': far.port,
          'addrs': ['127.0.0.1'],
        },
      ],
    });

    expect(
      await accepts.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    final peer = await FakePeer.handshakeV2(
      accepts.current,
      'far',
      await DeviceIdentity.generate(),
    );
    await waitForConnected(service, 'far');
    expect(
      service.connectionLog.forPeer('far').map((e) => e.text),
      contains(contains('says')),
    );
    await peer.close();
    await b.close();
  });

  test('reports about devices it is not looking for are ignored', () async {
    final b = await connect('b', exchanges: true);
    await say(b, {
      'type': 'peers',
      'peers': [
        {
          'userId': 'stranger',
          'port': 40402,
          'addrs': ['127.0.0.1'],
        },
        {'userId': 'junk', 'port': 'x', 'addrs': 5},
      ],
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await service.candidateAddresses('stranger'), isEmpty);
    expect(service.connectedPeerIds.value, {'b'});
    await b.close();
  });

  test('reported addresses are tried after discovery, before remembered '
      'ones', () async {
    final far = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(far.close);
    await book.remember(
      'far',
      host: '10.1.1.1',
      port: 40402,
      source: AddressSource.dialed,
    );
    book.setAutoConnect('far', on: true);
    service.dialTimeout = const Duration(milliseconds: 200);
    await service.startReconnectingOnly();
    final b = await connect('b', exchanges: true);
    await nextOf(b, 'peers_want');
    await say(b, {
      'type': 'peers',
      'peers': [
        {
          'userId': 'far',
          'port': far.port,
          'addrs': ['127.0.0.1'],
        },
      ],
    });
    await waitUntil(
      () => service.connectionLog.forPeer('far').isNotEmpty,
      'no report logged',
    );
    final candidates = await service.candidateAddresses('far');
    expect(candidates.first, ('127.0.0.1', far.port));
    expect(candidates, contains(('10.1.1.1', 40402)));
    await b.close();
  });
}
