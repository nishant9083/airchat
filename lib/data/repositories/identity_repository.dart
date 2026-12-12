import 'package:airchat/data/db/app_database.dart';
import 'package:drift/drift.dart';

/// Identity keys of peers (trust on first use) and their verification state.
class IdentityRepository {
  IdentityRepository(this._db);

  final AppDatabase _db;

  Future<PeerIdentityRow?> find(String peerId) => (_db.select(
    _db.peerIdentities,
  )..where((i) => i.peerId.equals(peerId))).getSingleOrNull();

  Stream<PeerIdentityRow?> watch(String peerId) => (_db.select(
    _db.peerIdentities,
  )..where((i) => i.peerId.equals(peerId))).watchSingleOrNull();

  /// Remembers [key] for a peer seen for the first time.
  Future<void> remember(String peerId, List<int> key) => _db
      .into(_db.peerIdentities)
      .insert(
        PeerIdentitiesCompanion.insert(
          peerId: peerId,
          publicKey: Uint8List.fromList(key),
        ),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> setPending(String peerId, List<int>? key) =>
      (_db.update(
        _db.peerIdentities,
      )..where((i) => i.peerId.equals(peerId))).write(
        PeerIdentitiesCompanion(
          pendingKey: Value(key == null ? null : Uint8List.fromList(key)),
        ),
      );

  /// Accepts the key the peer presented after a change. The new key is not
  /// verified until the user compares safety numbers again.
  Future<void> acceptPending(String peerId) => _db
      .customStatement(
        'UPDATE peer_identities SET public_key = pending_key, '
        'pending_key = NULL, verified = 0 '
        'WHERE peer_id = ? AND pending_key IS NOT NULL',
        [peerId],
      )
      .then((_) => _db.markTablesUpdated({_db.peerIdentities}));

  Future<void> setVerified(String peerId, {required bool verified}) =>
      (_db.update(_db.peerIdentities)..where((i) => i.peerId.equals(peerId)))
          .write(PeerIdentitiesCompanion(verified: Value(verified)));

  /// Forgets the peer's key, so the next key it presents is trusted on first
  /// use again.
  Future<void> forget(String peerId) => (_db.delete(
    _db.peerIdentities,
  )..where((i) => i.peerId.equals(peerId))).go();
}
