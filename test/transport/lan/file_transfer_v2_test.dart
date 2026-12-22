import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/transport/lan/files/chunk_cipher.dart';
import 'package:airchat/transport/lan/files/file_frames.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_peer.dart';

/// Protocol v2 file transfer between two real service instances: chunked
/// streaming, resume after a dropped connection, and tamper handling. See
/// docs/transport/protocol.md#46-file-transfer-v2.
void main() {
  late Directory root;
  late LanConnectionService alice;
  late LanConnectionService bob;

  Future<LanConnectionService> device(String id) async {
    final dir = await Directory(p.join(root.path, id)).create();
    final s = LanConnectionService()
      ..userId = id
      ..name = id
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => dir.path)
      ..identity = await DeviceIdentity.generate()
      ..trust = MemoryPeerTrust();
    await s.startServer();
    return s;
  }

  Future<void> connect() async {
    await alice.connectToAddress('127.0.0.1', bob.tcpPort);
    await waitForConnected(bob, 'alice');
    await waitForConnected(alice, 'bob');
  }

  LanPeer bobPeer() =>
      LanPeer(userId: 'bob', name: 'bob', ip: '127.0.0.1', port: bob.tcpPort);

  Future<File> randomFile(String name, int size) async {
    final rnd = Random(size);
    final bytes = Uint8List(size);
    for (var i = 0; i < size; i++) {
      bytes[i] = rnd.nextInt(256);
    }
    return File(p.join(root.path, name)).writeAsBytes(bytes);
  }

  /// Completes with bob's final progress event for [id].
  Future<Map<String, dynamic>> bobFinishes(String id) =>
      bob.fileTransferProgressStream.firstWhere(
        (e) =>
            e['id'] == id &&
            (e['status'] == TransferStatus.success ||
                e['status'] == TransferStatus.failed),
      );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('airchat_ft2_');
    alice = await device('alice');
    bob = await device('bob');
    await connect();
  });

  tearDown(() async {
    await alice.stopServer();
    await bob.stopServer();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await root.delete(recursive: true);
  });

  test('the sender can name the kind (a sticker)', () async {
    final file = await randomFile('Sticker.webp', 1000);
    final offered = bob.fileEventStream.first;
    final done = bobFinishes('st');
    await alice.sendFile('st', bobPeer(), file.path, fileType: 'sticker');
    expect((await offered)['fileType'], 'sticker');
    final result = await done;
    expect(result['status'], TransferStatus.success);
    // Filed with stickers, out of the gallery.
    expect(
      p.isWithin(
        p.join(root.path, 'bob', MediaFolder.stickers.path()),
        result['filePath'] as String,
      ),
      isTrue,
    );
  });

  test('a caption travels with the file', () async {
    final file = await randomFile('beach.jpg', 1000);
    final offered = bob.fileEventStream.first;
    final done = bobFinishes('cap');
    await alice.sendFile('cap', bobPeer(), file.path, caption: 'At the beach');
    expect((await offered)['caption'], 'At the beach');
    expect((await done)['status'], TransferStatus.success);
  });

  test('without a caption the offer has none', () async {
    final file = await randomFile('plain.jpg', 10);
    final offered = bob.fileEventStream.first;
    final done = bobFinishes('nocap');
    await alice.sendFile('nocap', bobPeer(), file.path);
    expect((await offered).containsKey('caption'), isFalse);
    await done;
  });

  test('a file streams in chunks and arrives intact', () async {
    const size = 20 * 64 * 1024 + 123;
    final file = await randomFile('report.pdf', size);
    final offered = bob.fileEventStream.first;
    final done = bobFinishes('m1');

    await alice.sendFile('m1', bobPeer(), file.path, fileName: 'report.pdf');

    final event = await offered;
    expect(event['from'], 'alice');
    expect(event['fileName'], 'report.pdf');
    expect(event['fileSize'], size);
    expect(event['timestamp'], 'm1');
    final result = await done;
    expect(result['status'], TransferStatus.success);
    final saved = File(result['filePath'] as String);
    expect(p.basename(saved.path), 'report.pdf');
    expect(await saved.readAsBytes(), await file.readAsBytes());
  });

  test('an empty file is sent as one empty chunk', () async {
    final file = await randomFile('empty.txt', 0);
    final done = bobFinishes('m0');
    await alice.sendFile('m0', bobPeer(), file.path);
    final result = await done;
    expect(result['status'], TransferStatus.success);
    expect(await File(result['filePath'] as String).length(), 0);
  });

  test('a dropped transfer resumes where it stopped', () async {
    const chunks = 24;
    final file = await randomFile('video.mp4', chunks * 64 * 1024 - 7);
    var dropped = false;
    // Chunks already on their way when the connection drops may still be
    // saved (they arrived intact), so how many were kept depends on timing:
    // record it rather than assume it.
    var kept = -1;
    bob.debugOnChunkWritten = (id, index) {
      kept = index;
      if (index == 5 && !dropped) {
        dropped = true;
        bob.dropConnection('alice');
      }
    };
    final paused = bob.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == 'm2' && e['status'] == TransferStatus.paused,
    );

    await expectLater(
      alice.sendFile('m2', bobPeer(), file.path),
      throwsA(isA<TransferInterrupted>()),
    );
    await paused;

    // Reconnect and send again: only the missing chunks travel.
    final resumedAt = <int>[];
    bob.debugOnChunkWritten = (id, index) => resumedAt.add(index);
    await connect();
    final done = bobFinishes('m2');
    await alice.sendFile('m2', bobPeer(), file.path);

    final result = await done;
    expect(result['status'], TransferStatus.success);
    expect(kept, greaterThanOrEqualTo(5));
    expect(kept, lessThan(chunks - 1));
    // Continues right after the last chunk saved, and sends each missing
    // chunk once, in order.
    expect(resumedAt, [for (var i = kept + 1; i < chunks; i++) i]);
    expect(
      await File(result['filePath'] as String).readAsBytes(),
      await file.readAsBytes(),
    );
  });

  test(
    'a reconnect takes the file over from the connection it replaces',
    () async {
      // The old connection is still saving a chunk that reached it before the
      // drop when the resend arrives on the new one. The new connection must
      // wait for it, or both write to the file and a chunk lands twice.
      const chunks = 16;
      final file = await randomFile('clip.mp4', chunks * 64 * 1024 - 3);
      final gate = Completer<void>();
      var held = false;
      bob.debugBeforeChunkSave = (id, index) async {
        if (index == 6 && !held) {
          held = true;
          bob.dropConnection('alice');
          await gate.future;
        }
      };
      await expectLater(
        alice.sendFile('m5', bobPeer(), file.path),
        throwsA(isA<TransferInterrupted>()),
      );
      expect(held, isTrue);

      // Reconnect and resend while chunk 6 is still held on the old one.
      final statuses = <int>[];
      final sub = bob.fileTransferProgressStream
          .where((e) => e['id'] == 'm5')
          .listen((e) => statuses.add(e['status'] as int));
      addTearDown(sub.cancel);
      await connect();
      final done = bobFinishes('m5');
      final resend = alice.sendFile('m5', bobPeer(), file.path);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      gate.complete();
      await resend;

      final result = await done;
      expect(result['status'], TransferStatus.success);
      expect(
        await File(result['filePath'] as String).readAsBytes(),
        await file.readAsBytes(),
      );
      // The old connection closing doesn't mark it paused afterwards.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(statuses.last, TransferStatus.success);
    },
  );

  group('cancel', () {
    Future<Map<String, dynamic>> status(
      LanConnectionService s,
      String id,
      int status,
    ) => s.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == id && e['status'] == status,
    );

    test('the sender cancels: both sides stop, nothing is kept', () async {
      final file = await randomFile('big.bin', 30 * 64 * 1024);
      final written = <int>[];
      bob.debugOnChunkWritten = (id, index) {
        written.add(index);
        if (index == 3) alice.cancelFile('bob', 'c1');
      };
      final bobCanceled = status(bob, 'c1', TransferStatus.canceled);
      final aliceCanceled = status(alice, 'c1', TransferStatus.canceled);

      await expectLater(
        alice.sendFile('c1', bobPeer(), file.path),
        throwsA(isA<TransferCanceled>()),
      );
      await aliceCanceled;
      await bobCanceled;
      expect(written.length, lessThan(30));

      // Sending again starts from the beginning and completes.
      written.clear();
      bob.debugOnChunkWritten = (id, index) => written.add(index);
      final done = bobFinishes('c1');
      await alice.sendFile('c1', bobPeer(), file.path);
      expect((await done)['status'], TransferStatus.success);
      expect(written.first, 0, reason: 'the partial data was deleted');
    });

    test(
      'the receiver cancels: the sender stops with TransferCanceled',
      () async {
        final file = await randomFile('big2.bin', 30 * 64 * 1024);
        bob.debugOnChunkWritten = (id, index) {
          if (index == 2) bob.cancelFile('alice', 'c2');
        };
        final aliceCanceled = status(alice, 'c2', TransferStatus.canceled);
        final bobCanceled = status(bob, 'c2', TransferStatus.canceled);

        await expectLater(
          alice.sendFile('c2', bobPeer(), file.path),
          throwsA(isA<TransferCanceled>()),
        );
        await aliceCanceled;
        await bobCanceled;
        // The connection is still usable.
        expect(alice.connectedPeers.map((p) => p.userId), contains('bob'));
      },
    );

    test('a file cancelled while queued is never offered', () async {
      final first = await randomFile('first.bin', 8 * 64 * 1024);
      final second = await randomFile('second.bin', 1024);
      final offers = <String>[];
      final sub = bob.fileEventStream.listen(
        (e) => offers.add(e['timestamp'] as String),
      );
      final a = alice.sendFile('q1', bobPeer(), first.path);
      final b = alice.sendFile('q2', bobPeer(), second.path);
      await alice.cancelFile('bob', 'q2');
      await a;
      await expectLater(b, throwsA(isA<TransferCanceled>()));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(offers, ['q1']);
      await sub.cancel();
    });
  });

  test('a file the receiver already saved is not sent again', () async {
    final file = await randomFile('photo.jpg', 3 * 64 * 1024);
    var done = bobFinishes('m3');
    await alice.sendFile('m3', bobPeer(), file.path);
    await done;

    final chunks = <int>[];
    bob.debugOnChunkWritten = (id, index) => chunks.add(index);
    final aliceDone = alice.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == 'm3' && e['status'] == TransferStatus.success,
    );
    await alice.sendFile('m3', bobPeer(), file.path);
    await aliceDone;
    expect(chunks, isEmpty);
    done = Future.value(const {});
  });

  test('a changed source file starts over instead of mixing data', () async {
    final file = await randomFile('doc.bin', 10 * 64 * 1024);
    var dropped = false;
    bob.debugOnChunkWritten = (id, index) {
      if (index == 3 && !dropped) {
        dropped = true;
        bob.dropConnection('alice');
      }
    };
    // Bob finishes the chunk he was writing when the connection dropped,
    // then pauses; only after that do new chunks belong to the new file.
    final bobPaused = bob.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == 'm4' && e['status'] == TransferStatus.paused,
    );
    await expectLater(
      alice.sendFile('m4', bobPeer(), file.path),
      throwsA(isA<TransferInterrupted>()),
    );
    await bobPaused;

    // Same name, new contents (and a new modification time).
    final changed = await randomFile('doc.bin', 10 * 64 * 1024 + 1);
    await changed.setLastModified(DateTime.now().add(const Duration(hours: 1)));
    final firstChunk = <int>[];
    bob.debugOnChunkWritten = (id, index) => firstChunk.add(index);
    await connect();
    final done = bobFinishes('m4');
    await alice.sendFile('m4', bobPeer(), changed.path);
    final result = await done;
    expect(firstChunk.first, 0);
    expect(
      await File(result['filePath'] as String).readAsBytes(),
      await changed.readAsBytes(),
    );
  });

  test('pings and messages during a big transfer keep the connection', () async {
    // Fresh devices that ping constantly, so keep-alive frames and messages
    // land while the sender is waiting for a chunk to flush. Writing to a
    // socket mid-flush used to throw, and the answer to a ping closed the
    // connection over and over.
    final carol = await device('carol')
      ..keepAliveInterval = const Duration(milliseconds: 5);
    final dave = await device('dave')
      ..keepAliveInterval = const Duration(milliseconds: 5);
    addTearDown(carol.stopServer);
    addTearDown(dave.stopServer);
    await carol.connectToAddress('127.0.0.1', dave.tcpPort);
    await waitForConnected(dave, 'carol');
    await waitForConnected(carol, 'dave');
    var drops = 0;
    void watch() {
      if (!carol.connectedPeerIds.value.contains('dave')) drops++;
    }

    carol.connectedPeerIds.addListener(watch);
    addTearDown(() => carol.connectedPeerIds.removeListener(watch));
    final davePeer = LanPeer(
      userId: 'dave',
      name: 'dave',
      ip: '127.0.0.1',
      port: dave.tcpPort,
    );
    final messages = <String>[];
    final got = dave.messageEventStream.listen(
      (m) => messages.add(m['message'] as String),
    );
    addTearDown(got.cancel);

    final file = await randomFile('big.bin', 100 * 64 * 1024);
    final done = dave.fileTransferProgressStream.firstWhere(
      (e) =>
          e['id'] == 'big' &&
          (e['status'] == TransferStatus.success ||
              e['status'] == TransferStatus.failed),
    );
    final sending = carol.sendFile('big', davePeer, file.path);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await carol.sendMessage('t$i', davePeer, 'hi $i', null);
    }
    await sending;
    final result = await done;
    expect(result['status'], TransferStatus.success);
    expect(
      await File(result['filePath'] as String).readAsBytes(),
      await file.readAsBytes(),
    );
    await waitUntil(() => messages.length == 20, 'messages missing');
    expect(drops, 0);
  });

  test('a v1 peer still gets the old whole-file format', () async {
    final v1 = LanConnectionService()
      ..userId = 'carol'
      ..name = 'carol'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => root.path)
      ..identity = null
      ..trust = MemoryPeerTrust();
    await v1.startServer();
    addTearDown(v1.stopServer);
    await alice.connectToAddress('127.0.0.1', v1.tcpPort);
    await waitForConnected(alice, 'carol');
    expect(alice.protocolOf('carol'), 1);

    final file = await randomFile('old.txt', 5000);
    final done = v1.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == 'm5' && e['status'] == TransferStatus.success,
    );
    final offered = v1.fileEventStream.first;
    await alice.sendFile(
      'm5',
      LanPeer(userId: 'carol', name: 'carol', ip: '127.0.0.1', port: 0),
      file.path,
    );
    await done;
    final path = (await offered)['filePath'] as String;
    expect(await File(path).readAsBytes(), await file.readAsBytes());
  });

  group('from a hostile sender', () {
    late FakePeer mallory;
    late SecretKey key;

    setUp(() async {
      mallory = await FakePeer.connectV2(
        bob.tcpPort,
        'mallory',
        await DeviceIdentity.generate(),
      );
      await waitForConnected(bob, 'mallory');
      key = SecretKey(await mallory.crypto.exportKeyBytes());
    });
    tearDown(() => mallory.close());

    Future<Map<String, dynamic>> offer(String id, String name, int size) async {
      await mallory.sendSealed(FrameType.fileOffer, {
        'id': id,
        'fileName': name,
        'fileSize': size,
        'fileType': 'file',
        'chunkSize': 64 * 1024,
        'fingerprint': '$size:1',
      });
      return mallory.openSealed(await mallory.next(), FrameType.fileAccept);
    }

    Future<void> sendChunk(
      String id,
      List<int> plain, {
      required int index,
      required bool last,
      int? sealAs,
    }) async {
      final sealed = await ChunkCipher.seal(
        key,
        plain,
        fileId: id,
        index: sealAs ?? index,
        last: last,
      );
      mallory.send(
        FrameType.fileChunk,
        FileChunk(
          fileId: id,
          index: index,
          last: last,
          sealed: sealed,
        ).encode(),
      );
    }

    test('a file name cannot escape its media folder', () async {
      final accept = await offer('x1', '../../evil.txt', 3);
      expect(accept['offset'], 0);
      final done = bobFinishes('x1');
      await sendChunk('x1', [1, 2, 3], index: 0, last: true);
      final path = (await done)['filePath'] as String;
      expect(
        p.isWithin(
          p.join(root.path, 'bob', MediaFolder.documents.path()),
          path,
        ),
        isTrue,
      );
      expect(p.basename(path), 'evil.txt');
      final confirm = await mallory.openSealed(
        await mallory.next(),
        FrameType.fileAccept,
      );
      expect(confirm, {'id': 'x1', 'offset': 3, 'done': true});
    });

    test('a replayed or reordered chunk fails the transfer', () async {
      await offer('x2', 'data.bin', 3 * 64 * 1024);
      final done = bobFinishes('x2');
      // Sealed as chunk 1 but sent as chunk 0: decryption fails.
      await sendChunk(
        'x2',
        List.filled(64 * 1024, 9),
        index: 0,
        last: false,
        sealAs: 1,
      );
      expect((await done)['status'], TransferStatus.failed);
      final cancel = await mallory.openSealed(
        await mallory.next(),
        FrameType.fileCancel,
      );
      expect(cancel['id'], 'x2');
      final partials = Directory(p.join(root.path, 'bob', '.partial'));
      expect(partials.listSync(), isEmpty, reason: 'received data deleted');
    });

    test('a skipped chunk fails the transfer', () async {
      await offer('x5', 'gap.bin', 3 * 64 * 1024);
      final done = bobFinishes('x5');
      // Validly sealed chunk 1, but chunk 0 never came.
      await sendChunk('x5', List.filled(64 * 1024, 2), index: 1, last: false);
      expect((await done)['status'], TransferStatus.failed);
    });

    test('a file cut short (early last chunk) fails', () async {
      await offer('x3', 'short.bin', 2 * 64 * 1024);
      final done = bobFinishes('x3');
      await sendChunk('x3', List.filled(64 * 1024, 1), index: 0, last: true);
      expect((await done)['status'], TransferStatus.failed);
    });

    test('an offer with another chunk size is refused', () async {
      await mallory.sendSealed(FrameType.fileOffer, {
        'id': 'x4',
        'fileName': 'a',
        'fileSize': 10,
        'fileType': 'file',
        'chunkSize': 1,
        'fingerprint': '10:1',
      });
      await mallory.closedByServer();
    });
  });
}
