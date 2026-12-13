import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Encryption of one file chunk (protocol v2).
///
/// Each chunk is its own AES-256-GCM message with a random nonce. The
/// associated data binds it to its file, its position and whether it is the
/// last one, so chunks can't be reordered, moved to another file, or cut
/// off early without the receiver noticing. See
/// `docs/transport/protocol.md#46-file-transfer-v2`.
///
/// Sealed chunk layout: `nonce (12) ‖ ciphertext ‖ mac (16)`.
abstract final class ChunkCipher {
  static final AesGcm _aes = AesGcm.with256bits();

  static const int nonceLength = 12;
  static const int macLength = 16;
  static const int overhead = nonceLength + macLength;

  /// The associated data for chunk [index] of file [fileId].
  static List<int> aad(String fileId, int index, {required bool last}) {
    final b = BytesBuilder(copy: false)
      ..add(utf8.encode('airchat-v2-chunk'))
      ..addByte(0)
      ..add(utf8.encode(fileId))
      ..addByte(0)
      ..add((ByteData(8)..setUint64(0, index)).buffer.asUint8List())
      ..addByte(last ? 1 : 0);
    return b.takeBytes();
  }

  static Future<Uint8List> seal(
    SecretKey key,
    List<int> plain, {
    required String fileId,
    required int index,
    required bool last,
  }) async {
    final box = await _aes.encrypt(
      plain,
      secretKey: key,
      aad: aad(fileId, index, last: last),
    );
    final out = BytesBuilder(copy: false)
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return out.takeBytes();
  }

  /// Throws [SecretBoxAuthenticationError] if the chunk was modified, belongs
  /// to another file or position, or was encrypted under another key.
  static Future<Uint8List> open(
    SecretKey key,
    Uint8List sealed, {
    required String fileId,
    required int index,
    required bool last,
  }) async {
    if (sealed.length < overhead) {
      throw const FormatException('Chunk too short');
    }
    final box = SecretBox(
      Uint8List.sublistView(sealed, nonceLength, sealed.length - macLength),
      nonce: Uint8List.sublistView(sealed, 0, nonceLength),
      mac: Mac(Uint8List.sublistView(sealed, sealed.length - macLength)),
    );
    final plain = await _aes.decrypt(
      box,
      secretKey: key,
      aad: aad(fileId, index, last: last),
    );
    return plain is Uint8List ? plain : Uint8List.fromList(plain);
  }
}

/// Runs [ChunkCipher] on a background isolate, so encrypting a large file
/// doesn't block the UI. One worker per connection; requests are answered
/// in order.
class ChunkCipherWorker {
  ChunkCipherWorker._(this._isolate, this._send, this._replies);

  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _replies;
  final Map<int, Completer<Uint8List>> _pending = {};
  int _next = 0;
  bool _closed = false;

  static Future<ChunkCipherWorker> start(List<int> keyBytes) async {
    final replies = ReceivePort();
    final isolate = await Isolate.spawn(_main, (
      replies.sendPort,
      Uint8List.fromList(keyBytes),
    ), debugName: 'airchat-chunk-cipher');
    final it = StreamIterator<Object?>(replies);
    await it.moveNext();
    final send = it.current! as SendPort;
    final worker = ChunkCipherWorker._(isolate, send, replies);
    unawaited(worker._listen(it));
    return worker;
  }

  Future<void> _listen(StreamIterator<Object?> it) async {
    while (await it.moveNext()) {
      final (seq, ok, data) = it.current! as (int, bool, Object);
      final c = _pending.remove(seq);
      if (c == null) continue;
      if (ok) {
        c.complete((data as TransferableTypedData).materialize().asUint8List());
      } else {
        c.completeError(_WorkerError(data as String));
      }
    }
  }

  Future<Uint8List> seal(
    Uint8List plain, {
    required String fileId,
    required int index,
    required bool last,
  }) => _request(true, plain, fileId, index, last);

  Future<Uint8List> open(
    Uint8List sealed, {
    required String fileId,
    required int index,
    required bool last,
  }) => _request(false, sealed, fileId, index, last);

  Future<Uint8List> _request(
    bool seal,
    Uint8List data,
    String fileId,
    int index,
    bool last,
  ) {
    if (_closed) return Future.error(StateError('Chunk worker closed'));
    final seq = _next++;
    final c = Completer<Uint8List>();
    _pending[seq] = c;
    _send.send((
      seq,
      seal,
      TransferableTypedData.fromList([data]),
      fileId,
      index,
      last,
    ));
    return c.future;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    _replies.close();
    for (final c in _pending.values) {
      c.completeError(StateError('Chunk worker closed'));
    }
    _pending.clear();
  }

  static Future<void> _main((SendPort, Uint8List) args) async {
    final (reply, keyBytes) = args;
    final key = SecretKey(keyBytes);
    final requests = ReceivePort();
    reply.send(requests.sendPort);
    await for (final msg in requests) {
      final (seq, seal, data, fileId, index, last) =
          msg as (int, bool, TransferableTypedData, String, int, bool);
      try {
        final bytes = data.materialize().asUint8List();
        final out = seal
            ? await ChunkCipher.seal(
                key,
                bytes,
                fileId: fileId,
                index: index,
                last: last,
              )
            : await ChunkCipher.open(
                key,
                bytes,
                fileId: fileId,
                index: index,
                last: last,
              );
        reply.send((seq, true, TransferableTypedData.fromList([out])));
      } catch (e) {
        reply.send((seq, false, '$e'));
      }
    }
  }
}

/// A chunk failed to decrypt or encrypt in the worker.
class _WorkerError implements Exception {
  _WorkerError(this.message);
  final String message;
  @override
  String toString() => 'Chunk cipher failed: $message';
}
