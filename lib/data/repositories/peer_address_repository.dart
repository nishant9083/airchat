import 'package:airchat/data/db/app_database.dart';
import 'package:drift/drift.dart';

/// Addresses devices were reached at (schema 5). See
/// docs/transport/discovery.md.
class PeerAddressRepository {
  PeerAddressRepository(this._db);

  final AppDatabase _db;

  /// Addresses kept per device; older ones are dropped.
  static const int maxPerPeer = 5;

  /// [peerId]'s addresses, most recently successful first.
  Future<List<PeerAddressRow>> forPeer(String peerId) =>
      (_db.select(_db.peerAddresses)
            ..where((a) => a.peerId.equals(peerId))
            ..orderBy([(a) => OrderingTerm.desc(a.lastSuccessAt)]))
          .get();

  /// [forPeer], now and after every change.
  Stream<List<PeerAddressRow>> watchForPeer(String peerId) =>
      (_db.select(_db.peerAddresses)
            ..where((a) => a.peerId.equals(peerId))
            ..orderBy([(a) => OrderingTerm.desc(a.lastSuccessAt)]))
          .watch();

  /// Records a completed handshake with [peerId] at [host]:[port] now (or
  /// at [at]), keeping the [maxPerPeer] most recent addresses.
  Future<void> remember(
    String peerId, {
    required String host,
    required int port,
    required String source,
    DateTime? at,
  }) => _db.transaction(() async {
    await _db
        .into(_db.peerAddresses)
        .insertOnConflictUpdate(
          PeerAddressesCompanion.insert(
            peerId: peerId,
            host: host,
            port: port,
            source: source,
            lastSuccessAt: at ?? DateTime.now(),
          ),
        );
    final all = await forPeer(peerId);
    for (final old in all.skip(maxPerPeer)) {
      await (_db.delete(_db.peerAddresses)..where(
            (a) =>
                a.peerId.equals(peerId) &
                a.host.equals(old.host) &
                a.port.equals(old.port),
          ))
          .go();
    }
  });
}
