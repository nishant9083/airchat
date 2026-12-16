import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_peer.dart';

void main() {
  final service = LanConnectionService();
  late Directory filesDir;
  var peerCount = 0;

  setUpAll(() async {
    filesDir = await Directory.systemTemp.createTemp('airchat_test_');
    service
      ..userId = 'local-user'
      ..name = 'Local'
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => filesDir.path);
    await service.startServer();
  });

  tearDownAll(() async {
    await service.stopServer();
    await filesDir.delete(recursive: true);
  });

  Future<FakePeer> newPeer() async {
    final peer = await FakePeer.connect(service.tcpPort, 'peer-${peerCount++}');
    await waitForConnected(service, peer.userId);
    return peer;
  }

  test('handshake completes and an incoming message is decrypted', () async {
    final peer = await newPeer();
    final received = service.messageEventStream.first;
    peer.socket.add(
      await peer.chatFrame({
        'type': 'message',
        'from': peer.userId,
        'message': 'hello',
        'timestamp': 't1',
      }),
    );
    expect((await received)['message'], 'hello');
    await peer.close();
  });

  test(
    'no actions are sent to a v1 peer (it would show them as text)',
    () async {
      final peer = await newPeer();
      expect(
        () => service.sendAction(peer.userId, {'type': 'reaction'}),
        throwsStateError,
      );
      await peer.close();
    },
  );

  test('sender id comes from the connection, not the payload', () async {
    final peer = await newPeer();
    final received = service.messageEventStream.first;
    peer.socket.add(
      await peer.chatFrame({'from': 'someone-else', 'message': 'spoofed'}),
    );
    expect((await received)['from'], peer.userId);
    await peer.close();
  });

  test('messages from two peers both decrypt (multi-peer key bug)', () async {
    final a = await newPeer();
    final b = await newPeer();
    final received = service.messageEventStream.take(2).toList();
    a.socket.add(await a.chatFrame({'from': a.userId, 'message': 'from a'}));
    b.socket.add(await b.chatFrame({'from': b.userId, 'message': 'from b'}));
    expect(
      (await received).map((m) => m['message']),
      unorderedEquals(['from a', 'from b']),
    );
    await a.close();
    await b.close();
  });

  test('outgoing messages are encrypted for the right peer', () async {
    final peer = await newPeer();
    await service.sendMessage(
      'id-1',
      LanPeer(userId: peer.userId, name: 'Fake', ip: '127.0.0.1', port: 0),
      'hi there',
      null,
    );
    final frame = await peer.next();
    expect(frame.type, FrameType.chatMessage);
    final enc = jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
    final plain = await peer.crypto.decrypt(
      nonce: enc['nonce'] as String,
      cipherText: List<int>.from(enc['cipherText'] as List),
      mac: enc['mac'] as String,
    );
    final msg = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    expect(msg['message'], 'hi there');
    expect(msg['from'], 'local-user');
    await peer.close();
  });

  test('a file sent in one burst arrives intact (async listen bug), '
      'and a hostile name stays inside its media folder', () async {
    final peer = await newPeer();
    final content = List<int>.generate(50000, (i) => (i * 7) % 256);
    const id = 'file-1';

    final header = service.fileEventStream.first;
    final done = service.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == id && e['status'] != TransferStatus.inProgress,
    );

    // Header, all chunks and end in a single write: v1.0 dropped chunks that
    // arrived while the header was still being processed.
    peer.socket.add(await peer.fileFrames('../../escape.bin', content, id: id));

    final path = (await header)['filePath'] as String;
    expect((await done)['status'], TransferStatus.success);

    final receivedDir = p.join(filesDir.path, MediaFolder.documents.path());
    expect(p.isWithin(receivedDir, path), isTrue);
    expect(p.basename(path), 'escape.bin');
    expect(await File(path).readAsBytes(), content);
    await peer.close();
  });

  test('an outgoing file header carries the message id', () async {
    final peer = await newPeer();
    final file = File(p.join(filesDir.path, 'out.txt'))
      ..writeAsStringSync('payload');
    final sending = service.sendFile(
      'msg-42',
      LanPeer(userId: peer.userId, name: 'Fake', ip: '127.0.0.1', port: 0),
      file.path,
    );
    final frame = await peer.next();
    expect(frame.type, FrameType.fileHeader);
    final header =
        jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
    expect(header['timestamp'], 'msg-42');
    await sending;
    await peer.close();
  });

  test('a tampered file is reported as failed and not saved', () async {
    final peer = await newPeer();
    const id = 'file-2';
    final bytes = await peer.fileFrames(
      'bad.bin',
      List.filled(5000, 1),
      id: id,
    );
    // Flip a byte inside the first data frame's payload.
    final headerLen = 5 + ByteData.sublistView(bytes).getUint32(1);
    bytes[headerLen + 5 + 10] ^= 0xFF;

    final header = service.fileEventStream.first;
    final done = service.fileTransferProgressStream.firstWhere(
      (e) => e['id'] == id && e['status'] != TransferStatus.inProgress,
    );
    peer.socket.add(bytes);

    final path = (await header)['filePath'] as String;
    expect((await done)['status'], TransferStatus.failed);
    expect(File(path).existsSync(), isFalse);
    await peer.close();
  });

  test('disconnecting removes the peer from connectedPeerIds', () async {
    final peer = await newPeer();
    expect(service.connectedPeerIds.value, contains(peer.userId));
    await peer.close();
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (service.connectedPeerIds.value.contains(peer.userId)) {
      if (DateTime.now().isAfter(deadline)) fail('peer still listed');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
}
