import 'dart:io';

import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_address_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_db.dart';

/// Opening a database written by an older schema upgrades it in place.
void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = await Directory.systemTemp.createTemp('airchat_migration_');
    file = File(p.join(dir.path, 'airchat.sqlite'));
  });

  tearDown(() => dir.delete(recursive: true));

  /// Writes a schema 2 database with Bob and one message: today's schema
  /// with the schema 3–5 additions taken out again.
  Future<void> writeSchema2() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customStatement(
      "INSERT INTO peers (id, display_name, last_seen_at) VALUES ('bob', 'Bob', 0)",
    );
    await db.customStatement(
      'INSERT INTO messages (peer_id, id, outgoing, kind, body, created_at, '
      "delivery, is_read) VALUES ('bob', 'm1', 0, 'text', 'old', 0, "
      "'received', 1)",
    );
    await db.customStatement('ALTER TABLE peers DROP COLUMN pinned_at');
    await db.customStatement('ALTER TABLE messages DROP COLUMN call_video');
    await db.customStatement('ALTER TABLE peers DROP COLUMN auto_connect');
    await db.customStatement('DROP TABLE peer_addresses');
    await db.customStatement('PRAGMA user_version = 2');
    await db.close();
  }

  /// Writes a schema 1 database with one message: today's schema with the
  /// schema 2–5 additions taken out again.
  Future<void> writeSchema1() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customStatement(
      "INSERT INTO peers (id, display_name, last_seen_at) VALUES ('bob', 'Bob', 0)",
    );
    await db.customStatement(
      'INSERT INTO messages (peer_id, id, outgoing, kind, body, created_at, '
      "delivery, is_read) VALUES ('bob', 'm1', 0, 'text', 'old', 0, "
      "'received', 1)",
    );
    for (final column in [
      'reply_to_id',
      'edited_at',
      'deleted_at',
      'my_reaction',
      'their_reaction',
    ]) {
      await db.customStatement('ALTER TABLE messages DROP COLUMN $column');
    }
    await db.customStatement('DROP TABLE pending_actions');
    await db.customStatement('ALTER TABLE peers DROP COLUMN pinned_at');
    await db.customStatement('ALTER TABLE messages DROP COLUMN call_video');
    await db.customStatement('ALTER TABLE peers DROP COLUMN auto_connect');
    await db.customStatement('DROP TABLE peer_addresses');
    await db.customStatement('PRAGMA user_version = 1');
    await db.close();
  }

  test('schema 1 → 2 keeps messages and adds replies, edits, '
      'reactions and pending actions', () async {
    await writeSchema1();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final repo = MessageRepository(db);

    final old = (await repo.find('bob', 'm1'))!;
    expect(old.body, 'old');
    expect(old.replyToId, isNull);
    expect(old.deletedAt, isNull);

    await repo.setReaction('bob', 'm1', mine: false, emoji: '👍');
    await repo.insert(textMessage('bob', 'm2', at: DateTime.now()).copyWith());
    await repo.queueAction('bob', '{"type":"reaction"}');
    expect((await repo.find('bob', 'm1'))!.theirReaction, '👍');
    expect(await repo.pendingActions('bob'), hasLength(1));
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
  });

  test('schema 2 → 3 keeps chats and adds pinning', () async {
    await writeSchema2();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final peers = PeerRepository(db);
    expect((await peers.find('bob'))!.pinnedAt, isNull);
    expect((await MessageRepository(db).find('bob', 'm1'))!.body, 'old');

    await peers.setPinned(['bob'], pinned: true);
    expect((await peers.find('bob'))!.pinnedAt, isNotNull);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
  });

  /// Writes a schema 3 database with Bob and a voice call logged before
  /// call types were stored.
  Future<void> writeSchema3() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customStatement(
      "INSERT INTO peers (id, display_name, last_seen_at) VALUES ('bob', 'Bob', 0)",
    );
    await db.customStatement(
      'INSERT INTO messages (peer_id, id, outgoing, kind, body, created_at, '
      "delivery, is_read, call_duration) VALUES ('bob', 'c1', 1, 'call', "
      "'Outgoing', 0, 'sent', 1, '01:05')",
    );
    await db.customStatement('ALTER TABLE messages DROP COLUMN call_video');
    await db.customStatement('ALTER TABLE peers DROP COLUMN auto_connect');
    await db.customStatement('DROP TABLE peer_addresses');
    await db.customStatement('PRAGMA user_version = 3');
    await db.close();
  }

  test('schema 3 → 4 keeps the call log, older calls count as voice', () async {
    await writeSchema3();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final old = (await MessageRepository(db).find('bob', 'c1'))!;
    expect(old.callDuration, '01:05');
    expect(old.callVideo, isFalse);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
  });

  /// Writes a schema 4 database with Bob: today's schema without the
  /// schema 5 additions.
  Future<void> writeSchema4() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customStatement(
      "INSERT INTO peers (id, display_name, last_seen_at) VALUES ('bob', 'Bob', 0)",
    );
    await db.customStatement('ALTER TABLE peers DROP COLUMN auto_connect');
    await db.customStatement('DROP TABLE peer_addresses');
    await db.customStatement('PRAGMA user_version = 4');
    await db.close();
  }

  test('schema 4 → 5: existing chats auto-connect, addresses can be '
      'remembered', () async {
    await writeSchema4();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect((await PeerRepository(db).find('bob'))!.autoConnect, isTrue);
    expect(await PeerRepository(db).watchAutoConnectIds().first, {'bob'});

    final addresses = PeerAddressRepository(db);
    expect(await addresses.forPeer('bob'), isEmpty);
    await addresses.remember(
      'bob',
      host: '192.168.1.30',
      port: 40402,
      source: 'dialed',
    );
    expect((await addresses.forPeer('bob')).single.host, '192.168.1.30');
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
  });
}
