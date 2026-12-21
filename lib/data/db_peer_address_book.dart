import 'package:airchat/data/repositories/peer_address_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/transport/peer_address_book.dart';

/// [PeerAddressBook] stored in the database: auto-connect is the
/// `peers.auto_connect` flag of the chat list, addresses are the
/// `peer_addresses` table. See docs/transport/discovery.md.
class DbPeerAddressBook implements PeerAddressBook {
  DbPeerAddressBook({
    required PeerRepository peers,
    required PeerAddressRepository addresses,
  }) : _peers = peers,
       _addresses = addresses;

  final PeerRepository _peers;
  final PeerAddressRepository _addresses;

  @override
  Stream<Set<String>> watchAutoConnect() =>
      _peers.watchAutoConnectIds().distinct(_sameSet);

  @override
  Future<List<PeerAddress>> addresses(String peerId) async => [
    for (final row in await _addresses.forPeer(peerId))
      PeerAddress(
        host: row.host,
        port: row.port,
        source:
            AddressSource.values.asNameMap()[row.source] ??
            AddressSource.dialed,
        lastSuccessAt: row.lastSuccessAt,
      ),
  ];

  @override
  Future<void> remember(
    String peerId, {
    required String host,
    required int port,
    required AddressSource source,
  }) =>
      _addresses.remember(peerId, host: host, port: port, source: source.name);

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}
