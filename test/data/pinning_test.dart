import 'dart:io';

import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_service_test.dart' show FakeTransport;
import 'test_db.dart';

/// Pinned chats: their order in the chat list and the limit.
void main() {
  late AppDatabase db;
  late MessageRepository repo;
  late ChatService service;
  late Directory tmp;

  setUp(() async {
    db = openTestDatabase();
    repo = MessageRepository(db);
    tmp = await Directory.systemTemp.createTemp('airchat_pins');
    service = ChatService(
      peers: PeerRepository(db),
      messages: repo,
      transport: FakeTransport(),
      filesDir: () async => tmp.path,
    );
    // Alice is the oldest chat, Erin the newest.
    final t0 = DateTime(2026, 12, 16, 9);
    for (final (i, name) in ['alice', 'bob', 'carol', 'dave', 'erin'].indexed) {
      await PeerRepository(db).recordSeen(name, displayName: name);
      await repo.insert(
        textMessage(name, 'm$i', at: t0.add(Duration(minutes: i))),
      );
    }
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  Future<List<String>> order() async => [
    for (final c in await repo.watchChatList().first) c.peer.id,
  ];

  test('pinned chats come first, the latest pinned on top', () async {
    expect(await order(), ['erin', 'dave', 'carol', 'bob', 'alice']);

    expect(await service.setPinned(['alice'], pinned: true), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(await service.setPinned(['carol'], pinned: true), isTrue);
    expect(await order(), ['carol', 'alice', 'erin', 'dave', 'bob']);

    // Pinning one that is pinned already keeps its place.
    expect(await service.setPinned(['alice', 'carol'], pinned: true), isTrue);
    expect(await order(), ['carol', 'alice', 'erin', 'dave', 'bob']);

    expect(await service.setPinned(['carol'], pinned: false), isTrue);
    expect(await order(), ['alice', 'erin', 'dave', 'carol', 'bob']);
  });

  test('at most three chats can be pinned; going over pins none', () async {
    expect(
      await service.setPinned(['alice', 'bob', 'carol'], pinned: true),
      isTrue,
    );
    expect(await service.setPinned(['dave'], pinned: true), isFalse);
    expect(await service.setPinned(['dave', 'erin'], pinned: true), isFalse);
    expect(await PeerRepository(db).pinnedIds(), {'alice', 'bob', 'carol'});

    await service.setPinned(['bob'], pinned: false);
    expect(await service.setPinned(['dave'], pinned: true), isTrue);
    expect(ChatService.maxPinned, 3);
  });
}
