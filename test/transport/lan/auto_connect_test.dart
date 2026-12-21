import 'dart:async';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/peer_address_book.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_peer.dart';

/// Reconnecting known devices without anything queued: remembered
/// addresses, reconnect after a drop, network changes. See
/// docs/transport/discovery.md#reconnecting.
void main() {
  late LanConnectionService service;
  late MemoryPeerAddressBook book;
  late Directory filesDir;
  late List<String> ownAddresses;

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('airchat_auto_');
    book = MemoryPeerAddressBook();
    ownAddresses = ['192.168.0.115'];
    service = LanConnectionService()
      ..userId = 'local-user'
      ..name = 'Local'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => filesDir.path)
      ..identity = await DeviceIdentity.generate()
      ..trust = MemoryPeerTrust()
      ..addressBook = book
      ..reconnectAfterDrop = const Duration(milliseconds: 50)
      ..listAddresses = (() async => ownAddresses);
    await service.startServer();
  });

  tearDown(() async {
    await service.stopReconnectingOnly();
    await service.stopServer();
    await filesDir.delete(recursive: true);
  });

  /// A device on another subnet: discovery never sees it, but it answers
  /// connections on [server] and completes the v2 handshake as [id].
  Future<StreamIterator<Socket>> farDevice(ServerSocket server) async =>
      StreamIterator(server);

  /// Identity keys of the fake devices: the same device keeps its key.
  final identities = <String, DeviceIdentity>{};

  Future<FakePeer> answer(StreamIterator<Socket> accepts, String id) async {
    expect(
      await accepts.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    return FakePeer.handshakeV2(
      accepts.current,
      id,
      identities[id] ??= await DeviceIdentity.generate(),
    );
  }

  test('an auto-connect peer is dialled at its remembered address, with '
      'nothing queued and no discovery', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    await book.remember(
      'far',
      host: '127.0.0.1',
      port: server.port,
      source: AddressSource.dialed,
    );
    book.setAutoConnect('far', on: true);

    await service.startReconnectingOnly();
    final peer = await answer(await farDevice(server), 'far');
    await waitForConnected(service, 'far');
    await peer.close();
  });

  test('a dropped auto-connect peer is reconnected by itself', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final accepts = await farDevice(server);
    await book.remember(
      'far',
      host: '127.0.0.1',
      port: server.port,
      source: AddressSource.dialed,
    );
    book.setAutoConnect('far', on: true);
    await service.startReconnectingOnly();
    final first = await answer(accepts, 'far');
    await waitForConnected(service, 'far');

    first.socket.destroy(); // network change, Wi-Fi blip
    await waitUntil(
      () => !service.connectedPeerIds.value.contains('far'),
      'drop not noticed',
    );
    final second = await answer(accepts, 'far');
    await waitForConnected(service, 'far');
    await second.close();
  });

  test('switching discovery off doesn\'t stop reconnecting', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final accepts = await farDevice(server);
    await book.remember(
      'far',
      host: '127.0.0.1',
      port: server.port,
      source: AddressSource.dialed,
    );
    service.watchConnectivity = false;
    await service.startDiscovery(
      userId: 'local-user',
      name: 'Local',
      tcpPort: service.tcpPort,
    );
    await service.stopDiscovery();

    // Still following the auto-connect list, and dialling what's added.
    book.setAutoConnect('far', on: true);
    final peer = await answer(accepts, 'far');
    await waitForConnected(service, 'far');

    // And reconnects after a drop.
    await peer.close();
    await waitUntil(
      () => !service.connectedPeerIds.value.contains('far'),
      'drop not noticed',
    );
    final again = await answer(accepts, 'far');
    await waitForConnected(service, 'far');
    await again.close();
  });

  test('turning auto-connect off stops reconnecting', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final accepts = await farDevice(server);
    await book.remember(
      'far',
      host: '127.0.0.1',
      port: server.port,
      source: AddressSource.dialed,
    );
    book.setAutoConnect('far', on: true);
    await service.startReconnectingOnly();
    final first = await answer(accepts, 'far');
    await waitForConnected(service, 'far');

    book.setAutoConnect('far', on: false);
    await Future<void>.delayed(Duration.zero);
    first.socket.destroy();
    await waitUntil(
      () => !service.connectedPeerIds.value.contains('far'),
      'drop not noticed',
    );
    expect(
      await accepts.moveNext().timeout(
        const Duration(milliseconds: 600),
        onTimeout: () => false,
      ),
      isFalse,
    );
  });

  test('a completed handshake is remembered: dialled and incoming', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final accepted = server.first;
    final connecting = service.connectToAddress('127.0.0.1', server.port);
    final out = await FakePeer.handshakeV2(
      await accepted,
      'typed',
      await DeviceIdentity.generate(),
    );
    await connecting;
    final dialed = (await savedAddresses(book, 'typed')).single;
    expect(
      (dialed.host, dialed.port, dialed.source),
      ('127.0.0.1', server.port, AddressSource.dialed),
    );
    await out.close();

    final incoming = await FakePeer.connectV2(
      service.tcpPort,
      'caller',
      await DeviceIdentity.generate(),
      announcePort: 4321,
    );
    final seen = (await savedAddresses(book, 'caller')).single;
    expect((seen.port, seen.source), (4321, AddressSource.incoming));
    await incoming.close();
  });

  test('a network change retries at once, ignoring the backoff', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final accepts = await farDevice(server);
    // Known, but with no address yet: the first attempt finds nothing to
    // dial and the peer backs off.
    book.setAutoConnect('far', on: true);
    await service.startReconnectingOnly();
    await waitUntil(
      () => service.backoff.nextAttempt('far') != null,
      'first attempt not made',
    );
    expect(service.backoff.isDue('far'), isFalse);

    await book.remember(
      'far',
      host: '127.0.0.1',
      port: server.port,
      source: AddressSource.dialed,
    );
    ownAddresses = ['192.168.1.42']; // moved to another subnet, same Wi-Fi
    await service.checkNetworkNow();
    final peer = await answer(accepts, 'far');
    await waitForConnected(service, 'far');
    await peer.close();
  });

  test('no change in addresses: no retry', () async {
    book.setAutoConnect('far', on: true);
    await service.startReconnectingOnly();
    await waitUntil(
      () => service.backoff.nextAttempt('far') != null,
      'first attempt not made',
    );
    final next = service.backoff.nextAttempt('far');
    await service.checkNetworkNow();
    expect(service.backoff.nextAttempt('far'), next);
  });

  test('candidates: discovery first, then remembered (latest first), '
      'without repeats', () async {
    await book.remember(
      'p',
      host: '10.0.0.1',
      port: 40402,
      source: AddressSource.dialed,
    );
    await book.remember(
      'p',
      host: '10.0.0.2',
      port: 40402,
      source: AddressSource.incoming,
    );
    service.directory.add(
      const PeerSighting(
        userId: 'p',
        name: 'P',
        host: '10.0.0.1',
        port: 40402,
        source: SightingSource.broadcast,
      ),
    );
    expect(await service.candidateAddresses('p'), [
      ('10.0.0.1', 40402),
      ('10.0.0.2', 40402),
    ]);
    expect(await service.candidateAddresses('unknown'), isEmpty);
  });
}

/// Waits until [book] has an address for [peerId] and returns them.
Future<List<PeerAddress>> savedAddresses(
  MemoryPeerAddressBook book,
  String peerId,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (true) {
    final list = await book.addresses(peerId);
    if (list.isNotEmpty) return list;
    if (DateTime.now().isAfter(deadline)) fail('no address saved for $peerId');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
