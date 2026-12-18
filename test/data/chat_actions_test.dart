import 'dart:io';

import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'chat_service_test.dart' show FakeTransport;
import 'test_db.dart';

/// Replies, reactions, edits, deletion for everyone, forwarding, search and
/// the action outbox (protocol 4.7).
void main() {
  late AppDatabase db;
  late MessageRepository repo;
  late FakeTransport transport;
  late ChatService service;
  late Directory tmp;

  setUp(() async {
    db = openTestDatabase();
    repo = MessageRepository(db);
    transport = FakeTransport();
    tmp = await Directory.systemTemp.createTemp('airchat_actions');
    service = ChatService(
      peers: PeerRepository(db),
      messages: repo,
      transport: transport,
      filesDir: () async => tmp.path,
    )..start();
  });

  tearDown(() async {
    await service.stop();
    await transport.close();
    await db.close();
    await tmp.delete(recursive: true);
  });

  Future<void> incoming(Map<String, dynamic> event) async {
    transport.messages.add({'from': 'bob', ...event});
    await Future<void>.delayed(Duration.zero);
    await service.idle;
  }

  Future<String> sent(String text) async {
    await service.sendText('bob', text);
    return transport.sentTexts.last.$1;
  }

  Future<MessageRow> row(String id) async => (await repo.find('bob', id))!;

  group('replies', () {
    test('an outgoing reply carries the id it answers', () async {
      await incoming({'message': 'question?', 'timestamp': 'q1'});
      await service.sendText('bob', 'answer', replyTo: 'q1');
      final id = transport.sentTexts.last.$1;
      expect(transport.replies[id], 'q1');
      expect((await row(id)).replyToId, 'q1');
    });

    test('an incoming reply is stored; junk ids are ignored', () async {
      await incoming({'message': 'a', 'timestamp': 'm1', 'replyTo': 'x9'});
      await incoming({'message': 'b', 'timestamp': 'm2', 'replyTo': 42});
      await incoming({'message': 'c', 'timestamp': 'm3', 'replyTo': 'z' * 200});
      expect((await row('m1')).replyToId, 'x9');
      expect((await row('m2')).replyToId, isNull);
      expect((await row('m3')).replyToId, isNull);
    });
  });

  group('reactions', () {
    test('mine is stored and sent; theirs is stored', () async {
      await incoming({'message': 'hi', 'timestamp': 'm1'});
      await service.react('bob', 'm1', '👍');
      expect((await row('m1')).myReaction, '👍');
      expect(transport.sentActions.single.$2, {
        'type': 'reaction',
        'id': 'm1',
        'emoji': '👍',
      });

      await incoming({'type': 'reaction', 'id': 'm1', 'emoji': '❤️'});
      expect((await row('m1')).theirReaction, '❤️');
      await incoming({'type': 'reaction', 'id': 'm1', 'emoji': ''});
      expect((await row('m1')).theirReaction, isNull);
    });

    test('oversized reactions are ignored', () async {
      await incoming({'message': 'hi', 'timestamp': 'm1'});
      await incoming({'type': 'reaction', 'id': 'm1', 'emoji': 'x' * 40});
      expect((await row('m1')).theirReaction, isNull);
    });

    test('any single emoji is accepted, text is not', () async {
      await incoming({'message': 'hi', 'timestamp': 'm1'});
      // Family with skin tones: one emoji, 15 UTF-16 units.
      const family = '👩🏽\u200d👩🏽\u200d👧🏽';
      for (final emoji in ['🦄', '👍🏿', '🇮🇳', '1️⃣', family]) {
        await incoming({'type': 'reaction', 'id': 'm1', 'emoji': emoji});
        expect((await row('m1')).theirReaction, emoji, reason: emoji);
      }
      for (final bad in ['ok', '👍👍', '©', '1', '👍 ']) {
        await incoming({'type': 'reaction', 'id': 'm1', 'emoji': bad});
        expect((await row('m1')).theirReaction, family, reason: bad);
      }
      await expectLater(service.react('bob', 'm1', 'lol'), throwsArgumentError);
      expect(transport.sentActions, isEmpty);
    });
  });

  group('edits', () {
    test('editing a sent message updates it and tells the peer', () async {
      final id = await sent('helo');
      await service.editMessage('bob', id, 'hello');
      final m = await row(id);
      expect(m.body, 'hello');
      expect(m.editedAt, isNotNull);
      expect(transport.sentActions.single.$2, {
        'type': 'edit',
        'id': id,
        'message': 'hello',
      });
    });

    test('a queued message is just changed, without an edit action', () async {
      transport.online.clear();
      await service.sendText('bob', 'helo');
      final id = (await repo.outbox('bob')).single.id;
      await service.editMessage('bob', id, 'hello');
      expect((await row(id)).body, 'hello');
      expect(await repo.pendingActions('bob'), isEmpty);
    });

    test('the peer can only edit its own text messages', () async {
      final mine = await sent('mine');
      await incoming({'type': 'edit', 'id': mine, 'message': 'hacked'});
      expect((await row(mine)).body, 'mine');

      await incoming({'message': 'theirs', 'timestamp': 't1'});
      await incoming({'type': 'edit', 'id': 't1', 'message': 'theirs!'});
      expect((await row('t1')).body, 'theirs!');
      expect((await row('t1')).editedAt, isNotNull);
    });

    test('incoming messages cannot be edited from here', () async {
      await incoming({'message': 'theirs', 'timestamp': 't1'});
      await service.editMessage('bob', 't1', 'changed');
      expect((await row('t1')).body, 'theirs');
      expect(transport.sentActions, isEmpty);
    });
  });

  group('delete for everyone', () {
    test('sent messages become placeholders on both sides', () async {
      final id = await sent('oops');
      await service.react('bob', id, '😅');
      transport.sentActions.clear();
      await service.deleteForEveryone('bob', [id]);
      final m = await row(id);
      expect(m.deletedAt, isNotNull);
      expect(m.body, isEmpty);
      expect(m.myReaction, isNull);
      expect(transport.sentActions.single.$2, {
        'type': 'delete',
        'ids': [id],
      });
    });

    test('unsent messages are simply removed', () async {
      transport.online.clear();
      await service.sendText('bob', 'never mind');
      final id = (await repo.outbox('bob')).single.id;
      await service.deleteForEveryone('bob', [id]);
      expect(await repo.find('bob', id), isNull);
      expect(await repo.pendingActions('bob'), isEmpty);
    });

    test(
      'the peer can only delete its own messages, and their files',
      () async {
        final mine = await sent('mine');
        final file = File(p.join(tmp.path, 'pic.jpg'))..writeAsStringSync('x');
        await PeerRepository(db).recordSeen('bob');
        await repo.insert(
          MessagesCompanion.insert(
            peerId: 'bob',
            id: 'f1',
            outgoing: false,
            kind: MessageKind.image,
            createdAt: DateTime.now(),
            delivery: DeliveryStatus.received,
            filePath: Value(file.path),
            transferState: const Value(TransferState.completed),
          ),
        );
        await incoming({
          'type': 'delete',
          'ids': [mine, 'f1', 'missing'],
        });
        expect((await row(mine)).deletedAt, isNull);
        final f1 = await row('f1');
        expect(f1.deletedAt, isNotNull);
        expect(f1.filePath, isNull);
        expect(file.existsSync(), isFalse);
      },
    );
  });

  group('action outbox', () {
    test('actions wait for the peer and go out after its messages', () async {
      final id = await sent('hi');
      transport.online.clear();
      await service.react('bob', id, '🎉');
      await service.editMessage('bob', id, 'hi there');
      expect(transport.sentActions, isEmpty);
      expect(await repo.pendingActions('bob'), hasLength(2));
      expect(transport.wanted, contains('bob'));

      transport.online.add('bob');
      transport.connected.add('bob');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        [for (final a in transport.sentActions) a.$2['type']],
        ['reaction', 'edit'],
      );
      expect(await repo.pendingActions('bob'), isEmpty);
    });

    test('a v1 peer gets no actions; queued ones are dropped', () async {
      final id = await sent('hi');
      transport.online.clear();
      await service.react('bob', id, '👍');
      transport
        ..v2 = false
        ..online.add('bob')
        ..connected.add('bob');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(transport.sentActions, isEmpty);
      expect(await repo.pendingActions('bob'), isEmpty);
      expect((await row(id)).myReaction, '👍', reason: 'kept locally');
    });
  });

  test('forward sends copies to other chats, oldest first', () async {
    await incoming({'message': 'first', 'timestamp': 'a1'});
    await incoming({'message': 'second', 'timestamp': 'a2'});
    transport.online.add('carol');
    // Same second: order comes from the database, not the selection.
    await service.forward('bob', ['a2', 'a1'], ['carol']);
    expect(
      [
        for (final t in transport.sentTexts)
          if (t.$2 == 'carol') t.$3,
      ],
      ['first', 'second'],
    );
  });

  test('search finds text, case-insensitively, not deleted', () async {
    await incoming({'message': 'Library at 5', 'timestamp': 's1'});
    await incoming({'message': 'no match', 'timestamp': 's2'});
    final gone = await sent('library card');
    await service.deleteForEveryone('bob', [gone]);
    final hits = await repo.search('LIBRARY', peerId: 'bob');
    expect([for (final h in hits) h.id], ['s1']);
    expect(await repo.search('100%'), isEmpty);
  });

  test('search finds photo captions too', () async {
    transport.files.add({
      'from': 'bob',
      'fileName': 'a.jpg',
      'filePath': '/r/a.jpg',
      'fileType': 'image',
      'timestamp': 'p1',
      'caption': 'Library steps',
    });
    await Future<void>.delayed(Duration.zero);
    await service.idle;
    final hits = await repo.search('library', peerId: 'bob');
    expect([for (final h in hits) h.id], ['p1']);
  });
}
