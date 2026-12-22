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
  final sentFileTypes = <String?>[];
  final sentCaptions = <String?>[];
  final receiptEvents = StreamController<Map<String, dynamic>>.broadcast();
  final connected = StreamController<String>.broadcast();
  final sentReceipts = <(String, String, List<String>)>[];
  final online = <String>{'bob'};
  final wanted = <String>{};
  bool v2 = true;
  bool fail = false;

  /// When set, sendFile reports a dropped connection.
  bool interrupt = false;

  /// When set, sendFile reports the transfer was cancelled (by the peer).
  bool cancelSend = false;
  final cancelled = <(String, String)>[];

  @override
  Future<void> cancelFile(String peerId, String id) async {
    cancelled.add((peerId, id));
  }

  @override
  Stream<Map<String, dynamic>> get messageEvents => messages.stream;
  @override
  Stream<Map<String, dynamic>> get fileEvents => files.stream;
  @override
  Stream<Map<String, dynamic>> get transferProgress => progress.stream;

  @override
  Stream<Map<String, dynamic>> get receipts => receiptEvents.stream;
  @override
  Stream<String> get peerConnected => connected.stream;
  @override
  bool isConnected(String peerId) => online.contains(peerId);
  @override
  bool supportsReceipts(String peerId) => v2 && online.contains(peerId);
  @override
  Future<void> sendReceipt(
    String peerId,
    String status,
    List<String> ids,
  ) async {
    sentReceipts.add((peerId, status, ids));
  }

  @override
  void setWanted(String peerId, {required bool wanted}) =>
      wanted ? this.wanted.add(peerId) : this.wanted.remove(peerId);

  final replies = <String, String>{};
  final sentActions = <(String, Map<String, dynamic>)>[];

  @override
  Future<void> sendText(
    String id,
    String peerId,
    String text, {
    String? replyTo,
  }) async {
    if (fail) throw const SocketException('down');
    sentTexts.add((id, peerId, text));
    if (replyTo != null) replies[id] = replyTo;
  }

  @override
  Future<void> sendAction(String peerId, Map<String, dynamic> action) async {
    if (fail) throw const SocketException('down');
    if (!online.contains(peerId) || !v2) throw StateError('not v2');
    sentActions.add((peerId, action));
  }

  @override
  Future<void> sendFile(
    String id,
    String peerId,
    String filePath,
    String fileName, {
    String? fileType,
    String? caption,
  }) async {
    if (fail) throw const SocketException('down');
    sentFileTypes.add(fileType);
    sentCaptions.add(caption);
    if (interrupt) {
      online.remove(peerId);
      throw const TransferInterrupted('connection closed');
    }
    if (cancelSend) throw TransferCanceled(id);
    sentFiles.add((id, peerId, filePath));
  }

  Future<void> close() async {
    await messages.close();
    await files.close();
    await progress.close();
    await receiptEvents.close();
    await connected.close();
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
      filesDir: () async => tmp.path,
      hooks: ChatHooks(
        isInForeground: () => foreground,
        isChatOpen: (id) => id == openChat,
        notifyMessage: (peerId, sender, notice) async =>
            notified.add('$peerId $sender: ${notice.line}'),
        notifyIncomingCall: (peerId, name) async =>
            notified.add('call $peerId: $name'),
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
      expect(notified, ['bob Bob: b']);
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
      expect(notified, ['call bob: Bob']);
    },
  );

  test('typing and call signals are not stored or notified', () async {
    foreground = false;
    transport.messages
      ..add({'from': 'bob', 'type': 'typing', 'typing': true})
      ..add({'from': 'bob', 'type': 'call_signal', 'call': 'c', 'kind': 'ice'});
    await Future<void>.delayed(Duration.zero);
    await service.idle;
    expect(await repo.watchChatList().first, isEmpty);
    expect(notified, isEmpty);
  });

  test('a finished incoming file is handed to the media hook', () async {
    final received = <(String, MessageKind)>[];
    service.hooks = ChatHooks(
      mediaReceived: (path, kind) async => received.add((path, kind)),
    );
    transport.files.add({
      'from': 'bob',
      'fileName': 'a.jpg',
      'filePath': '/r/a.jpg',
      'fileType': 'image',
      'timestamp': 'g1',
    });
    transport.progress.add({
      'id': 'g1',
      'progress': 1.0,
      'status': TransferStatus.success,
      'filePath': '/r/a.jpg',
    });
    await Future<void>.delayed(Duration.zero);
    await service.idle;
    expect(received, [('/r/a.jpg', MessageKind.image)]);
  });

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

  test('sendText failure keeps the message queued for later', () async {
    transport.fail = true;
    await service.sendText('bob', 'hi');
    final rows = await repo.watchConversation('bob').first;
    expect(rows.single.delivery, DeliveryStatus.queued);
    expect(transport.wanted, {'bob'});
  });

  test('offline messages wait, then go out in order on connect', () async {
    transport.online.clear();
    await service.sendText('carol', 'one');
    await service.sendText('carol', 'two');
    expect(transport.sentTexts, isEmpty);
    expect(transport.wanted, {'carol'});
    final queued = await repo.watchConversation('carol').first;
    expect(queued.map((m) => m.delivery).toSet(), {DeliveryStatus.queued});

    transport.online.add('carol');
    transport.connected.add('carol');
    await Future<void>.delayed(Duration.zero);
    await service.flush('carol');

    expect(transport.sentTexts.map((s) => s.$3), ['one', 'two']);
    expect(transport.wanted, isEmpty);
    final sent = await repo.watchConversation('carol').first;
    expect(sent.map((m) => m.delivery).toSet(), {DeliveryStatus.sent});
  });

  test('on reconnect, unacknowledged texts to a v2 peer are resent', () async {
    await service.sendText('bob', 'hi');
    expect(transport.sentTexts, hasLength(1));

    transport.connected.add('bob');
    await Future<void>.delayed(Duration.zero);
    await service.flush('bob');
    expect(transport.sentTexts, hasLength(2));
    expect(transport.sentTexts[0].$1, transport.sentTexts[1].$1);

    // A v1 peer can't drop duplicates, so nothing is resent.
    transport.v2 = false;
    transport.connected.add('bob');
    await Future<void>.delayed(Duration.zero);
    await service.flush('bob');
    expect(transport.sentTexts, hasLength(2));
  });

  test('receipts move delivery forward only', () async {
    await service.sendText('bob', 'hi');
    final id = transport.sentTexts.single.$1;

    transport.receiptEvents.add({
      'from': 'bob',
      'status': 'read',
      'ids': [id],
    });
    transport.receiptEvents.add({
      'from': 'bob',
      'status': 'delivered',
      'ids': [id],
    });
    // A receipt from someone else changes nothing.
    transport.receiptEvents.add({
      'from': 'mallory',
      'status': 'delivered',
      'ids': [id],
    });
    await Future<void>.delayed(Duration.zero);
    await service.idle;
    expect((await repo.find('bob', id))!.delivery, DeliveryStatus.read);
  });

  test(
    'incoming text is acknowledged once and duplicates are dropped',
    () async {
      for (var i = 0; i < 2; i++) {
        transport.messages.add({
          'from': 'bob',
          'message': 'a',
          'timestamp': 'm',
        });
      }
      await Future<void>.delayed(Duration.zero);
      await service.idle;

      expect(await repo.watchConversation('bob').first, hasLength(1));
      String show((String, String, List<String>) r) =>
          '${r.$1} ${r.$2} ${r.$3.join(',')}';
      expect(transport.sentReceipts.map(show), [
        'bob delivered m',
        'bob delivered m',
      ]);

      await service.markRead('bob');
      expect(show(transport.sentReceipts.last), 'bob read m');
    },
  );

  test('retry puts a failed attachment back in the outbox', () async {
    final src = File(p.join(tmp.path, 'a.txt'))..writeAsStringSync('x');
    transport.fail = true;
    await service.sendAttachment(
      'bob',
      sourcePath: src.path,
      name: 'a.txt',
      kind: MessageKind.file,
    );
    final failed = (await repo.watchConversation('bob').first).single;
    expect(failed.delivery, DeliveryStatus.failed);
    expect(failed.transferState, TransferState.failed);

    transport.fail = false;
    await service.retry('bob', failed.id);
    expect(transport.sentFiles.single.$1, failed.id);
    final row = (await repo.find('bob', failed.id))!;
    expect(row.delivery, DeliveryStatus.sent);
    expect(row.transferState, TransferState.inProgress);
  });

  test('an interrupted upload is paused and resumes on reconnect', () async {
    final src = File(p.join(tmp.path, 'big.bin'))..writeAsBytesSync([1, 2, 3]);
    transport.interrupt = true;
    await service.sendAttachment(
      'bob',
      sourcePath: src.path,
      name: 'big.bin',
      kind: MessageKind.file,
    );
    final paused = (await repo.watchConversation('bob').first).single;
    expect(paused.transferState, TransferState.paused);
    expect(paused.delivery, DeliveryStatus.queued);
    expect(transport.wanted, contains('bob'), reason: 'reconnect wanted');

    transport
      ..interrupt = false
      ..online.add('bob')
      ..connected.add('bob');
    await Future<void>.delayed(Duration.zero);
    await service.flush('bob');
    expect(transport.sentFiles.single.$1, paused.id);
    final row = (await repo.find('bob', paused.id))!;
    expect(row.delivery, DeliveryStatus.sent);
    expect(row.transferState, TransferState.inProgress);
  });

  test(
    'incoming paused then resumed transfer completes with its path',
    () async {
      transport.files.add({
        'from': 'bob',
        'fileName': 'v.mp4',
        'filePath': '/r/v.mp4',
        'fileType': 'video',
        'timestamp': 'f9',
      });
      transport.progress
        ..add({
          'id': 'f9',
          'progress': 0.4,
          'status': TransferStatus.inProgress,
        })
        ..add({'id': 'f9', 'progress': null, 'status': TransferStatus.paused});
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      var row = (await repo.find('bob', 'f9'))!;
      expect(row.transferState, TransferState.paused);
      expect(row.transferProgress, 0.4);

      // The sender offers it again after reconnecting.
      transport.files.add({
        'from': 'bob',
        'fileName': 'v.mp4',
        'filePath': '/r/v.mp4',
        'fileType': 'video',
        'timestamp': 'f9',
      });
      transport.progress.add({
        'id': 'f9',
        'progress': 1.0,
        'status': TransferStatus.success,
        'filePath': '/r/v (1).mp4',
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      row = (await repo.find('bob', 'f9'))!;
      expect(row.transferState, TransferState.completed);
      expect(row.filePath, '/r/v (1).mp4');
      expect(
        (await repo.watchConversation('bob').first).length,
        1,
        reason: 'no duplicate row',
      );
    },
  );

  test('sendAttachment copies the file and records the transfer', () async {
    final src = File(p.join(tmp.path, 'photo.jpg'))..writeAsBytesSync([1, 2]);
    await service.sendAttachment(
      'bob',
      sourcePath: src.path,
      name: 'photo.jpg',
      kind: MessageKind.image,
    );
    final (id, _, path) = transport.sentFiles.single;
    expect(
      p.dirname(path),
      p.join(tmp.path, 'Media', 'AirChat Images', 'Sent'),
    );
    expect(File(path).existsSync(), isTrue);

    final row = (await repo.find('bob', id))!;
    expect(row.mimeType, 'image/jpg');
    expect(row.fileSize, 2);
    expect(row.transferState, TransferState.inProgress);
  });

  test('a sticker is sent as a sticker; photos keep the default', () async {
    final sticker = File(p.join(tmp.path, 'Sticker.webp'))
      ..writeAsBytesSync([1]);
    final photo = File(p.join(tmp.path, 'p.png'))..writeAsBytesSync([1]);
    await service.sendAttachment(
      'bob',
      sourcePath: sticker.path,
      name: 'Sticker.webp',
      kind: MessageKind.sticker,
    );
    await service.sendAttachment(
      'bob',
      sourcePath: photo.path,
      name: 'p.png',
      kind: MessageKind.image,
    );
    expect(transport.sentFileTypes, ['sticker', null]);
  });

  test('a caption is stored with the photo and sent with it', () async {
    final photo = File(p.join(tmp.path, 'p.jpg'))..writeAsBytesSync([1]);
    await service.sendAttachment(
      'bob',
      sourcePath: photo.path,
      name: 'p.jpg',
      kind: MessageKind.image,
      caption: '  Look at this  ',
    );
    await service.sendAttachment(
      'bob',
      sourcePath: photo.path,
      name: 'p.jpg',
      kind: MessageKind.image,
    );
    expect(transport.sentCaptions, ['Look at this', null]);
    final rows = await repo.watchConversation('bob').first;
    expect(rows.map((m) => m.body), containsAll(['Look at this', '']));
  });

  test('incoming captions are kept, cleaned and capped', () async {
    for (final (id, caption) in <(String, Object?)>[
      ('c1', '  hello  '),
      ('c2', 42),
      ('c3', '   '),
      ('c4', 'x' * (maxCaptionLength + 50)),
    ]) {
      transport.files.add({
        'from': 'bob',
        'fileName': '$id.jpg',
        'filePath': '/r/$id.jpg',
        'fileType': 'image',
        'timestamp': id,
        'caption': caption,
      });
    }
    await Future<void>.delayed(Duration.zero);
    await service.idle;
    expect((await repo.find('bob', 'c1'))!.body, 'hello');
    expect((await repo.find('bob', 'c2'))!.body, '');
    expect((await repo.find('bob', 'c3'))!.body, '');
    expect((await repo.find('bob', 'c4'))!.body, hasLength(maxCaptionLength));
  });

  test('incoming files: stickers kept, other kinds become files', () async {
    for (final (id, type) in [
      ('s1', 'sticker'),
      ('s2', 'system'),
      ('s3', 'call'),
      ('s4', 'text'),
      ('s5', 'nonsense'),
    ]) {
      transport.files.add({
        'from': 'bob',
        'fileName': '$id.webp',
        'filePath': '/r/$id.webp',
        'fileType': type,
        'timestamp': id,
      });
    }
    await Future<void>.delayed(Duration.zero);
    await service.idle;
    expect((await repo.find('bob', 's1'))!.kind, MessageKind.sticker);
    for (final id in ['s2', 's3', 's4', 's5']) {
      expect((await repo.find('bob', id))!.kind, MessageKind.file, reason: id);
    }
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
    expect(log.single.call.callVideo, isFalse);
  });

  test('recordCall keeps whether it was a video call', () async {
    await service.recordCall('bob', id: 'v1', outgoing: true, video: true);
    final log = await repo.watchCallLog().first;
    expect(log.single.call.callVideo, isTrue);
  });

  group('cancelling transfers', () {
    Future<MessageRow> incoming(String id, {int size = 1000}) async {
      transport.files.add({
        'from': 'bob',
        'fileName': 'big.bin',
        'filePath': '/r/big.bin',
        'fileSize': size,
        'fileType': 'file',
        'timestamp': id,
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      return (await repo.find('bob', id))!;
    }

    test(
      'cancelling an incoming file marks it and tells the transport',
      () async {
        await incoming('f1');
        await service.cancelTransfer('bob', 'f1');
        final row = (await repo.find('bob', 'f1'))!;
        expect(row.transferState, TransferState.canceled);
        expect(transport.cancelled, [('bob', 'f1')]);

        // Progress already on its way must not revive it.
        transport.progress.add({
          'id': 'f1',
          'progress': 0.5,
          'status': TransferStatus.inProgress,
        });
        await Future<void>.delayed(Duration.zero);
        await service.idle;
        expect(
          (await repo.find('bob', 'f1'))!.transferState,
          TransferState.canceled,
        );
      },
    );

    test('a cancelled upload is not retried until the user asks', () async {
      final src = File(p.join(tmp.path, 'a.bin'))..writeAsBytesSync([1, 2]);
      transport.cancelSend = true;
      await service.sendAttachment(
        'bob',
        sourcePath: src.path,
        name: 'a.bin',
        kind: MessageKind.file,
      );
      final row = (await repo.watchConversation('bob').first).single;
      expect(row.transferState, TransferState.canceled);
      expect(row.delivery, DeliveryStatus.failed);

      // A reconnect doesn't send it again...
      transport.connected.add('bob');
      await Future<void>.delayed(Duration.zero);
      await service.flush('bob');
      expect(transport.sentFiles, isEmpty);

      // ...but retry does.
      transport.cancelSend = false;
      await service.retry('bob', row.id);
      expect(transport.sentFiles.single.$1, row.id);
    });

    test('cancelling a queued upload keeps it out of the outbox', () async {
      transport.online.clear();
      final src = File(p.join(tmp.path, 'b.bin'))..writeAsBytesSync([1]);
      await service.sendAttachment(
        'bob',
        sourcePath: src.path,
        name: 'b.bin',
        kind: MessageKind.file,
      );
      final row = (await repo.watchConversation('bob').first).single;
      expect(row.delivery, DeliveryStatus.queued);

      await service.cancelTransfer('bob', row.id);
      transport.online.add('bob');
      transport.connected.add('bob');
      await Future<void>.delayed(Duration.zero);
      await service.flush('bob');
      expect(transport.sentFiles, isEmpty);
      final after = (await repo.find('bob', row.id))!;
      expect(after.transferState, TransferState.canceled);
      expect(after.delivery, DeliveryStatus.failed);
    });

    Future<void> progress(String id, double? fraction, int status) async {
      transport.progress.add({
        'id': id,
        'progress': ?fraction,
        'status': status,
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
    }

    test('a file sent again after the receiver cancelled it arrives', () async {
      await incoming('f4');
      await service.cancelTransfer('bob', 'f4');
      expect(
        (await repo.find('bob', 'f4'))!.transferState,
        TransferState.canceled,
      );

      // The sender sends it again, under the same id.
      final again = await incoming('f4');
      expect(again.transferState, TransferState.inProgress);
      expect(again.transferProgress, 0);

      await progress('f4', 0.5, TransferStatus.inProgress);
      expect((await repo.find('bob', 'f4'))!.transferProgress, 0.5);
      await progress('f4', 1.0, TransferStatus.success);
      expect(
        (await repo.find('bob', 'f4'))!.transferState,
        TransferState.completed,
      );
    });

    test('a file sent again after the sender cancelled it arrives', () async {
      await incoming('f5');
      await progress('f5', null, TransferStatus.canceled);
      expect(
        (await repo.find('bob', 'f5'))!.transferState,
        TransferState.canceled,
      );

      await incoming('f5');
      await progress('f5', 1.0, TransferStatus.success);
      expect(
        (await repo.find('bob', 'f5'))!.transferState,
        TransferState.completed,
      );
    });

    test('a file sent again after it failed starts over', () async {
      await incoming('f6');
      await progress('f6', null, TransferStatus.failed);
      final again = await incoming('f6');
      expect(again.transferState, TransferState.inProgress);
    });

    test('an offer for a finished file leaves it finished', () async {
      await incoming('f7');
      await progress('f7', 1.0, TransferStatus.success);
      final again = await incoming('f7');
      expect(again.transferState, TransferState.completed);
    });

    test('a finished transfer cannot be cancelled', () async {
      await incoming('f2');
      transport.progress.add({
        'id': 'f2',
        'progress': 1.0,
        'status': TransferStatus.success,
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      await service.cancelTransfer('bob', 'f2');
      expect(
        (await repo.find('bob', 'f2'))!.transferState,
        TransferState.completed,
      );
      expect(transport.cancelled, isEmpty);
    });
  });

  test(
    'progress events feed the speed meter until the transfer ends',
    () async {
      transport.files.add({
        'from': 'bob',
        'fileName': 'v.bin',
        'filePath': '/r/v.bin',
        'fileSize': 1000000,
        'fileType': 'file',
        'timestamp': 'f3',
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      final changes = <String>[];
      final sub = service.meter.changes.listen(changes.add);
      for (final f in [0.1, 0.2]) {
        transport.progress.add({
          'id': 'f3',
          'progress': f,
          'status': TransferStatus.inProgress,
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await service.idle;
      }
      expect(service.meter.rateOf('f3')?.bytesPerSecond, greaterThan(0));

      transport.progress.add({
        'id': 'f3',
        'progress': 1.0,
        'status': TransferStatus.success,
      });
      await Future<void>.delayed(Duration.zero);
      await service.idle;
      expect(service.meter.rateOf('f3'), isNull);
      expect(changes, isNotEmpty);
      await sub.cancel();
    },
  );
}
