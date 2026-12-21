import 'dart:async';

import 'package:flutter/foundation.dart';

/// How an address was learned.
enum AddressSource {
  /// This device connected to the peer there.
  dialed,

  /// The peer connected from there. Behind NAT that is the router's
  /// address, which can't be dialled back.
  incoming,
}

/// An address a peer was reached at.
@immutable
class PeerAddress {
  const PeerAddress({
    required this.host,
    required this.port,
    required this.source,
    required this.lastSuccessAt,
  });

  final String host;
  final int port;
  final AddressSource source;

  /// When a connection at this address last completed its handshake.
  final DateTime lastSuccessAt;

  @override
  String toString() => 'PeerAddress($host:$port ${source.name})';
}

/// What the transport remembers about peers between runs: which ones to
/// connect to automatically, and where they were last reached.
///
/// The app stores this in the database (`DbPeerAddressBook`); tests and the
/// time before storage is ready use [MemoryPeerAddressBook]. See
/// docs/transport/discovery.md.
abstract interface class PeerAddressBook {
  /// The ids of peers to keep connected automatically, now and whenever the
  /// set changes (a chat added, deleted or its auto-connect turned off).
  Stream<Set<String>> watchAutoConnect();

  /// Remembered addresses of [peerId], most recently successful first.
  Future<List<PeerAddress>> addresses(String peerId);

  /// Records a completed handshake with [peerId] at [host]:[port].
  Future<void> remember(
    String peerId, {
    required String host,
    required int port,
    required AddressSource source,
  });
}

/// The most addresses remembered per peer.
const int maxAddressesPerPeer = 5;

/// [PeerAddressBook] in memory.
class MemoryPeerAddressBook implements PeerAddressBook {
  MemoryPeerAddressBook({Set<String> autoConnect = const {}})
    : _autoConnect = {...autoConnect};

  final Set<String> _autoConnect;
  final Map<String, List<PeerAddress>> _addresses = {};
  final _changes = StreamController<Set<String>>.broadcast();

  /// Turns auto-connect for [peerId] on or off.
  void setAutoConnect(String peerId, {required bool on}) {
    final changed = on ? _autoConnect.add(peerId) : _autoConnect.remove(peerId);
    if (changed) _changes.add(Set.unmodifiable(_autoConnect));
  }

  @override
  Stream<Set<String>> watchAutoConnect() async* {
    yield Set.unmodifiable(_autoConnect);
    yield* _changes.stream;
  }

  @override
  Future<List<PeerAddress>> addresses(String peerId) async =>
      List.unmodifiable(_addresses[peerId] ?? const []);

  @override
  Future<void> remember(
    String peerId, {
    required String host,
    required int port,
    required AddressSource source,
  }) async {
    final list = _addresses.putIfAbsent(peerId, () => [])
      ..removeWhere((a) => a.host == host && a.port == port)
      ..insert(
        0,
        PeerAddress(
          host: host,
          port: port,
          source: source,
          lastSuccessAt: DateTime.now(),
        ),
      );
    if (list.length > maxAddressesPerPeer) {
      list.removeRange(maxAddressesPerPeer, list.length);
    }
  }
}
