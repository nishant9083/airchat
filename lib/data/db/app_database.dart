import 'dart:io';

import 'package:airchat/data/db/tables.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

export 'package:airchat/data/db/tables.dart';

part 'app_database.g.dart';

/// The app's SQLite database (Drift).
///
/// Schema changes need a new [schemaVersion] and a step in [migration].
/// See docs/data/storage.md.
@DriftDatabase(
  tables: [Peers, Messages, PeerIdentities, PendingActions, PeerAddresses],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens `airchat.sqlite` in the platform's database folder.
  factory AppDatabase.open() => AppDatabase(
    driftDatabase(
      name: 'airchat',
      native: const DriftNativeOptions(databaseDirectory: databaseDirectory),
    ),
  );

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Replies, edits, deletion for everyone and reactions.
        await m.addColumn(messages, messages.replyToId);
        await m.addColumn(messages, messages.editedAt);
        await m.addColumn(messages, messages.deletedAt);
        await m.addColumn(messages, messages.myReaction);
        await m.addColumn(messages, messages.theirReaction);
        await m.createTable(pendingActions);
      }
      if (from < 3) {
        // Pinned chats.
        await m.addColumn(peers, peers.pinnedAt);
      }
      if (from < 4) {
        // Video calls in the call log.
        await m.addColumn(messages, messages.callVideo);
      }
      if (from < 5) {
        // Auto-connect and remembered addresses. Existing chats were all
        // connected before, so they auto-connect (the column's default).
        await m.addColumn(peers, peers.autoConnect);
        await m.createTable(peerAddresses);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

/// Folder holding the database. Windows keeps everything in
/// `%LOCALAPPDATA%\AirChat` (as v1 did); other platforms use the app support
/// folder, which is private and not shown to the user.
Future<String> databaseDirectory() async {
  if (Platform.isWindows) {
    final base =
        Platform.environment['LOCALAPPDATA'] ??
        (await getApplicationSupportDirectory()).path;
    return p.join(base, 'AirChat');
  }
  return (await getApplicationSupportDirectory()).path;
}
