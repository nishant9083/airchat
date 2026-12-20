import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  late PeerRepository peers;
  late MessageRepository messages;
  final t0 = DateTime(2026, 1, 1, 12);

  setUp(() async {
    db = openTestDatabase();
    peers = PeerRepository(db);
    messages = MessageRepository(db);
    await peers.recordSeen('alice', displayName: 'Alice', seenAt: t0);
    await peers.recordSeen('bob', displayName: 'Bob', seenAt: t0);
  });

  tearDown(() => db.close());

  test(
    'recordSeen creates once and keeps the name when none is given',
    () async {
      await peers.recordSeen('alice', seenAt: t0.add(const Duration(hours: 1)));
      final alice = await peers.find('alice');
      expect(alice!.displayName, 'Alice');
      expect(alice.lastSeenAt, t0.add(const Duration(hours: 1)));

      await peers.recordSeen('alice', displayName: 'Alice B');
      expect((await peers.find('alice'))!.displayName, 'Alice B');
    },
  );

  test(
    'conversation is newest first, ties broken by insertion order',
    () async {
      await messages.insert(textMessage('alice', 'a', at: t0));
      await messages.insert(textMessage('alice', 'b', at: t0));
      await messages.insert(
        textMessage('alice', 'c', at: t0.subtract(const Duration(minutes: 1))),
      );
      await messages.insert(textMessage('bob', 'x', at: t0));

      final rows = await messages.watchConversation('alice').first;
      expect(rows.map((m) => m.id), ['b', 'a', 'c']);

      final limited = await messages.watchConversation('alice', limit: 1).first;
      expect(limited.single.id, 'b');
    },
  );

  test('same message id from two peers does not collide', () async {
    await messages.insert(textMessage('alice', '1', at: t0));
    await messages.insert(textMessage('bob', '1', at: t0));
    expect(await messages.find('alice', '1'), isNotNull);
    expect(await messages.find('bob', '1'), isNotNull);
  });

  test('chat list has last message, unread count and activity order', () async {
    await messages.insert(textMessage('alice', 'a1', at: t0));
    await messages.insert(
      textMessage('alice', 'a2', at: t0.add(const Duration(minutes: 1))),
    );
    await messages.insert(
      textMessage(
        'alice',
        'a3',
        at: t0.add(const Duration(minutes: 2)),
        outgoing: true,
        body: 'mine',
      ),
    );
    await peers.recordSeen('carol', displayName: 'Carol', seenAt: t0);
    await messages.insert(
      textMessage('bob', 'b1', at: t0.add(const Duration(minutes: 5))),
    );

    final list = await messages.watchChatList().first;
    expect(list.map((s) => s.peer.id), ['bob', 'alice', 'carol']);

    final alice = list[1];
    expect(alice.peer.displayName, 'Alice');
    expect(alice.lastMessage!.body, 'mine');
    expect(alice.unreadCount, 2);
    expect(list[2].lastMessage, isNull);
    expect(list[2].unreadCount, 0);

    await messages.markConversationRead('alice');
    final after = await messages.watchChatList().first;
    expect(after[1].unreadCount, 0);
    expect(await messages.watchUnreadTotal().first, 1);
  });

  test('transfer updates touch only in-progress messages', () async {
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'alice',
        id: 'f1',
        outgoing: true,
        kind: MessageKind.file,
        createdAt: t0,
        delivery: DeliveryStatus.sending,
        transferState: const Value(TransferState.inProgress),
        transferProgress: const Value(0),
      ),
    );

    await messages.updateTransfer(
      'f1',
      state: TransferState.inProgress,
      progress: 0.5,
    );
    expect((await messages.find('alice', 'f1'))!.transferProgress, 0.5);

    await messages.updateTransfer('f1', state: TransferState.failed);
    final failed = (await messages.find('alice', 'f1'))!;
    expect(failed.transferState, TransferState.failed);
    expect(failed.delivery, DeliveryStatus.failed);

    // A late progress event must not revive a finished transfer.
    await messages.updateTransfer(
      'f1',
      state: TransferState.inProgress,
      progress: 0.9,
    );
    expect(
      (await messages.find('alice', 'f1'))!.transferState,
      TransferState.failed,
    );
  });

  test('recoverAfterRestart pauses transfers and requeues texts', () async {
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'bob',
        id: 'f2',
        outgoing: false,
        kind: MessageKind.image,
        createdAt: t0,
        delivery: DeliveryStatus.received,
        transferState: const Value(TransferState.inProgress),
      ),
    );
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'bob',
        id: 'f3',
        outgoing: true,
        kind: MessageKind.file,
        createdAt: t0,
        delivery: DeliveryStatus.sending,
        transferState: const Value(TransferState.inProgress),
        transferProgress: const Value(0.5),
      ),
    );
    await messages.insert(textMessage('bob', 't1', at: t0, outgoing: true));
    await messages.setDelivery('bob', 't1', DeliveryStatus.sending);

    await messages.recoverAfterRestart();
    final incoming = (await messages.find('bob', 'f2'))!;
    expect(incoming.transferState, TransferState.paused);
    expect(incoming.delivery, DeliveryStatus.received);
    final outgoing = (await messages.find('bob', 'f3'))!;
    expect(outgoing.transferState, TransferState.paused);
    expect(outgoing.delivery, DeliveryStatus.queued);
    expect(outgoing.transferProgress, 0.5);
    expect((await messages.outbox('bob')).map((m) => m.id), contains('f3'));
    expect((await messages.find('bob', 't1'))!.delivery, DeliveryStatus.queued);
  });

  test('a paused transfer resumes with its progress and new path', () async {
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'bob',
        id: 'f4',
        outgoing: true,
        kind: MessageKind.file,
        createdAt: t0,
        delivery: DeliveryStatus.queued,
        transferState: const Value(TransferState.paused),
        transferProgress: const Value(0.25),
      ),
    );
    await messages.startTransfer('bob', 'f4');
    var row = (await messages.find('bob', 'f4'))!;
    expect(row.transferState, TransferState.inProgress);
    expect(row.delivery, DeliveryStatus.sending);
    expect(row.transferProgress, 0.25);

    await messages.updateTransfer('f4', state: TransferState.paused);
    row = (await messages.find('bob', 'f4'))!;
    expect(row.transferState, TransferState.paused);
    expect(row.transferProgress, 0.25, reason: 'a pause keeps progress');

    await messages.updateTransfer(
      'f4',
      state: TransferState.completed,
      progress: 1,
      filePath: '/x/f4 (1).bin',
    );
    row = (await messages.find('bob', 'f4'))!;
    expect(row.transferState, TransferState.completed);
    expect(row.filePath, '/x/f4 (1).bin');
  });

  test('startTransfer starts a new transfer at 0', () async {
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'bob',
        id: 'f5',
        outgoing: true,
        kind: MessageKind.file,
        createdAt: t0,
        delivery: DeliveryStatus.queued,
      ),
    );
    await messages.startTransfer('bob', 'f5');
    expect((await messages.find('bob', 'f5'))!.transferProgress, 0);
  });

  test('outbox is oldest first; peersWithQueued lists waiting peers', () async {
    Future<void> queue(String peer, String id, DateTime at) async {
      await messages.insert(textMessage(peer, id, at: at, outgoing: true));
      await messages.setDelivery(peer, id, DeliveryStatus.queued);
    }

    await queue('alice', 'q2', t0.add(const Duration(minutes: 1)));
    await queue('alice', 'q1', t0);
    await queue('alice', 'q3', t0.add(const Duration(minutes: 1)));
    expect((await messages.outbox('alice')).map((m) => m.id), [
      'q1',
      'q2',
      'q3',
    ]);
    expect(await messages.peersWithQueued(), ['alice']);
  });

  test('markConversationRead returns unread ids except notices', () async {
    await messages.insert(textMessage('alice', 'a', at: t0));
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'alice',
        id: 'n',
        outgoing: false,
        kind: MessageKind.system,
        createdAt: t0,
        delivery: DeliveryStatus.received,
      ),
    );
    expect(await messages.markConversationRead('alice'), ['a']);
    expect(await messages.markConversationRead('alice'), isEmpty);
  });

  test('delete returns removed rows; deleting a peer cascades', () async {
    await messages.insert(textMessage('alice', 'a', at: t0));
    await messages.insert(textMessage('alice', 'b', at: t0));
    final removed = await messages.delete('alice', ['a', 'zzz']);
    expect(removed.map((m) => m.id), ['a']);

    await peers.delete('alice');
    expect(await messages.find('alice', 'b'), isNull);
  });

  test('call log joins the peer', () async {
    await messages.insert(
      MessagesCompanion.insert(
        peerId: 'bob',
        id: 'c1',
        outgoing: true,
        kind: MessageKind.call,
        body: const Value('Outgoing'),
        createdAt: t0,
        delivery: DeliveryStatus.sent,
        callDuration: const Value('01:05'),
      ),
    );
    final log = await messages.watchCallLog().first;
    expect(log.single.peer.displayName, 'Bob');
    expect(log.single.call.callDuration, '01:05');
  });

  test('shared files: sent, and received in full, newest first', () async {
    MessagesCompanion file(
      String peer,
      String id, {
      required bool outgoing,
      MessageKind kind = MessageKind.file,
      TransferState? state,
      DateTime? deletedAt,
      String? path = '/f',
      int minutes = 0,
    }) => MessagesCompanion.insert(
      peerId: peer,
      id: id,
      outgoing: outgoing,
      kind: kind,
      createdAt: t0.add(Duration(minutes: minutes)),
      delivery: outgoing ? DeliveryStatus.sent : DeliveryStatus.received,
      filePath: Value(path == null ? null : '$path$id'),
      transferState: Value(state),
      deletedAt: Value(deletedAt),
    );
    await messages.insert(file('alice', 'sent', outgoing: true));
    await messages.insert(
      file(
        'bob',
        'got',
        outgoing: false,
        kind: MessageKind.image,
        state: TransferState.completed,
        minutes: 1,
      ),
    );
    await messages.insert(
      file('bob', 'partial', outgoing: false, state: TransferState.paused),
    );
    await messages.insert(
      file('bob', 'deleted', outgoing: true, deletedAt: t0, minutes: 2),
    );
    await messages.insert(file('bob', 'nopath', outgoing: true, path: null));
    await messages.insert(textMessage('bob', 'text', at: t0));

    final shared = await messages.watchSharedFiles().first;
    expect(shared.map((f) => f.message.id), ['got', 'sent']);
    expect(shared.map((f) => f.peer.displayName), ['Bob', 'Alice']);
  });
}
