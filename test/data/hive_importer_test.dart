import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/legacy/chat_message.dart';
import 'package:airchat/data/legacy/chat_user.dart';
import 'package:airchat/data/legacy/hive_importer.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  final t0 = DateTime(2025, 6, 1, 9);

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  ChatMessage msg(
    String id, {
    String type = 'text',
    bool isMe = false,
    bool isRead = false,
    int? status,
    String? duration,
  }) => ChatMessage(
    id: id,
    senderId: isMe ? 'me' : 'peer',
    text: 'text $id',
    timestamp: t0,
    isMe: isMe,
    isRead: isRead,
    type: type,
    fileName: type == 'text' ? null : '$id.bin',
    filePath: type == 'text' ? null : '/files/$id.bin',
    status: status,
    duration: duration,
  );

  test('imports users and maps every field', () async {
    final users = [
      ChatUser(
        id: 'u1',
        name: 'Alice',
        lastSeen: t0,
        messages: [
          msg('1'),
          msg('2', isMe: true),
          msg('3', isMe: true, status: 2),
          msg('4', type: 'image', status: 1),
          msg('5', type: 'file', status: 3),
          msg('6', type: 'video', status: 4),
          msg('7', type: 'call', isMe: true, duration: '00:42'),
          msg('8', type: 'sticker'),
        ],
      ),
    ];

    expect(await HiveImporter(db).import(users), 8);

    final repo = MessageRepository(db);
    Future<MessageRow> get(String id) async => (await repo.find('u1', id))!;

    expect((await get('1')).delivery, DeliveryStatus.received);
    expect((await get('1')).isRead, isFalse);
    expect((await get('2')).delivery, DeliveryStatus.sent);
    expect((await get('2')).isRead, isTrue);
    expect((await get('3')).delivery, DeliveryStatus.failed);
    expect((await get('4')).transferState, TransferState.completed);
    expect((await get('4')).transferProgress, 1.0);
    expect((await get('5')).transferState, TransferState.failed);
    expect((await get('6')).transferState, TransferState.canceled);
    expect((await get('7')).kind, MessageKind.call);
    expect((await get('7')).callDuration, '00:42');
    expect((await get('7')).transferState, isNull);
    expect((await get('8')).kind, MessageKind.file);

    final list = await repo.watchChatList().first;
    expect(list.single.peer.displayName, 'Alice');
    expect(list.single.unreadCount, 5); // incoming: 1, 4, 5, 6, 8
  });

  test('running twice does not duplicate', () async {
    final users = [
      ChatUser(id: 'u1', name: 'A', lastSeen: t0, messages: [msg('1')]),
    ];
    await HiveImporter(db).import(users);
    await HiveImporter(db).import(users);
    final rows = await MessageRepository(db).watchConversation('u1').first;
    expect(rows, hasLength(1));
  });
}
