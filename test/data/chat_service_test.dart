import 'dart:async';
import 'dart:io';

import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_db.dart';

class FakeTransport implements ChatTransport {
  final messages = StreamController<Map<String, dynamic>>.broadcast();
  final files = StreamController<Map<String, dynamic>>.broadcast();
  final progress = StreamController<Map<String, dynamic>>.broadcast();
  final sentTexts = <(String, String, String)>[];
  final sentFiles = <(String, String, String)>[];
  bool fail = false;

  @override
  Stream<Map<String, dynamic>> get messageEvents => messages.stream;
  @override
  Stream<Map<String, dynamic>> get fileEvents => files.stream;
  @override
  Stream<Map<String, dynamic>> get transferProgress => progress.stream;

  @override
  Future<void> sendText(String id, String peerId, String text) async {
    if (fail) throw const SocketException('down');
    sentTexts.add((id, peerId, text));
  }

  @override
  Future<void> sendFile(
    String id,
    String peerId,
    String filePath,
    String fileName,
  ) async {
    if (fail) throw const SocketException('down');
    sentFiles.add((id, peerId, filePath));
  }

  Future<void> close() async {
    await messages.close();
    await files.close();
    await progress.close();
  }
}

void main() {
  late AppDatabase db;
  late MessageRepository repo;
  late FakeTransport transport;
  late ChatService service;
  late Directory tmp;
  final notified = <String>[];
  var foreground = true;
  String? openChat;

  setUp(() async {
    db = openTestDatabase();
    repo = MessageRepository(db);
    transport = FakeTransport();
    tmp = await Directory.systemTemp.createTemp('airchat_chat_service');
    foreground = true;
    openChat = null;
    notified.clear();
    service = ChatService(
      peers: PeerRepository(db),
      messages: repo,
      transport: transport,
      sentFilesDir: () async => p.join(tmp.path, 'sent'),
      hooks: ChatHooks(
        isInForeground: () => foreground,
        isChatOpen: (id) => id == openChat,
        notifyMessage: (title, body) async => notified.add('$title: $body'),
        notifyIncomingCall: (name) async => notified.add('call: $name'),
      ),
    )..start();
  });

  tearDown(() async {
    await service.stop();
    await transport.close();
    await db.close();
    await tmp.delete(recursive: true);
  });

  test('incoming text creates the peer and an unread message', () async {
    transport.messages.add({
      'from': 'bob',
      'name': 'Bob',
      'message': 'hello',
      'type': 'message',
      'timestamp': 'm1',
    });
    await Future<void>.delayed(Duration.zero);
    await service.idle;

    final list = await repo.watchChatList().first;
    expect(list.single.peer.displayName, 'Bob');
    expect(list.single.lastMessage!.body, 'hello');
    expect(list.single.unreadCount, 1);
    expect(notified, isEmpty);
  });

  test(
    'message is read when the chat is open; notifies in background',
    () async {
      openChat = 'bob';
      transport.messages.add({'from': 'bob', 'message': 'a', 'timestamp': '1'});
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      expect((await repo.find('bob', '1'))!.isRead, isTrue);

      foreground = false;
      transport.messages.add({
        'from': 'bob',
        'name': 'Bob',
        'message': 'b',
        'timestamp': '2',
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      expect((await repo.find('bob', '2'))!.isRead, isFalse);
      expect(notified, ['Bob: b']);
    },
  );

  test(
    'call signalling is not stored; invite notifies in background',
    () async {
      foreground = false;
      transport.messages.add({
        'from': 'bob',
        'name': 'Bob',
        'message': '__CALL_INVITE__',
        'type': 'call',
        'timestamp': 'c',
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      expect(await repo.watchChatList().first, isEmpty);
      expect(notified, ['call: Bob']);
    },
  );

  test('incoming file then progress, in order, even with no gap', () async {
    transport.files.add({
      'from': 'bob',
      'fileName': 'a.png',
      'filePath': '/r/a.png',
      'fileType': 'image',
      'timestamp': 'f1',
    });
    // The final status arrives before the insert above could have finished.
    transport.progress.add({
      'id': 'f1',
      'progress': 1.0,
      'status': TransferStatus.success,
    });
    await Future<void>.delayed(Duration.zero);
    await service.idle;

    final row = (await repo.find('bob', 'f1'))!;
    expect(row.kind, MessageKind.image);
    expect(row.transferState, TransferState.completed);
    expect(row.transferProgress, 1.0);
  });

  test('sendText stores, sends and marks sent', () async {
    await service.sendText('bob', 'hi');
    final (id, peer, text) = transport.sentTexts.single;
    expect((peer, text), ('bob', 'hi'));
    final row = (await repo.find('bob', id))!;
    expect(row.outgoing, isTrue);
    expect(row.delivery, DeliveryStatus.sent);
  });

  test('sendText failure keeps the message marked failed', () async {
    transport.fail = true;
    await expectLater(service.sendText('bob', 'hi'), throwsA(anything));
    final rows = await repo.watchConversation('bob').first;
    expect(rows.single.delivery, DeliveryStatus.failed);
  });

  test('sendAttachment copies the file and records the transfer', () async {
    final src = File(p.join(tmp.path, 'photo.jpg'))..writeAsBytesSync([1, 2]);
    await service.sendAttachment(
      'bob',
      sourcePath: src.path,
      name: 'photo.jpg',
      kind: MessageKind.image,
    );
    final (id, _, path) = transport.sentFiles.single;
    expect(p.dirname(path), p.join(tmp.path, 'sent'));
    expect(File(path).existsSync(), isTrue);

    final row = (await repo.find('bob', id))!;
    expect(row.mimeType, 'image/jpg');
    expect(row.fileSize, 2);
    expect(row.transferState, TransferState.inProgress);
  });

  test('deleteMessages can remove media files', () async {
    final src = File(p.join(tmp.path, 'doc.txt'))..writeAsStringSync('x');
    await service.sendAttachment(
      'bob',
      sourcePath: src.path,
      name: 'doc.txt',
      kind: MessageKind.file,
    );
    final (id, _, path) = transport.sentFiles.single;
    await service.deleteMessages('bob', [id], deleteMedia: true);
    expect(File(path).existsSync(), isFalse);
    expect(await repo.find('bob', id), isNull);
  });

  test('recordCall logs a call for an unknown peer', () async {
    await service.recordCall(
      'carol',
      id: 'call1',
      outgoing: false,
      duration: '00:10',
      peerName: 'Carol',
    );
    final log = await repo.watchCallLog().first;
    expect(log.single.peer.displayName, 'Carol');
    expect(log.single.call.body, 'Incoming');
  });
}
