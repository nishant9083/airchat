import 'package:airchat/data/db/app_database.dart';
import 'package:drift/drift.dart';

/// Devices we have talked to.
class PeerRepository {
  PeerRepository(this._db);

  final AppDatabase _db;

  Future<PeerRow?> find(String id) =>
      (_db.select(_db.peers)..where((p) => p.id.equals(id))).getSingleOrNull();

  Stream<PeerRow?> watch(String id) => (_db.select(
    _db.peers,
  )..where((p) => p.id.equals(id))).watchSingleOrNull();

  /// Records that [id] was seen now (or at [seenAt]). Creates the peer on
  /// first contact and keeps the display name current when one is given.
  Future<void> recordSeen(
    String id, {
    String? displayName,
    DateTime? seenAt,
  }) async {
    final now = seenAt ?? DateTime.now();
    await _db
        .into(_db.peers)
        .insert(
          PeersCompanion.insert(
            id: id,
            displayName: displayName ?? 'Unknown',
            lastSeenAt: now,
          ),
          onConflict: DoUpdate(
            (old) => PeersCompanion(
              lastSeenAt: Value(now),
              displayName: displayName == null
                  ? const Value.absent()
                  : Value(displayName),
            ),
          ),
        );
  }

  /// Ids of the pinned chats.
  Future<Set<String>> pinnedIds() async {
    final rows = await (_db.select(
      _db.peers,
    )..where((p) => p.pinnedAt.isNotNull())).get();
    return {for (final r in rows) r.id};
  }

  /// Pins the chats with [ids] to the top of the list (now), or unpins
  /// them.
  Future<void> setPinned(Iterable<String> ids, {required bool pinned}) =>
      (_db.update(_db.peers)..where((p) => p.id.isIn(ids))).write(
        PeersCompanion(pinnedAt: Value(pinned ? DateTime.now() : null)),
      );

  /// Ids of the chats whose device is connected to automatically, now and
  /// after every change.
  Stream<Set<String>> watchAutoConnectIds() =>
      (_db.selectOnly(_db.peers)
            ..addColumns([_db.peers.id])
            ..where(_db.peers.autoConnect.equals(true)))
          .watch()
          .map((rows) => {for (final r in rows) r.read(_db.peers.id)!});

  /// Turns connecting to [id]'s device automatically on or off.
  Future<void> setAutoConnect(String id, {required bool on}) =>
      (_db.update(_db.peers)..where((p) => p.id.equals(id))).write(
        PeersCompanion(autoConnect: Value(on)),
      );

  /// Deletes a peer and, through the foreign key, all their messages.
  Future<void> delete(String id) =>
      (_db.delete(_db.peers)..where((p) => p.id.equals(id))).go();
}
