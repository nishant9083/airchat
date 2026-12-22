import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:webcrypto/webcrypto.dart' as wc;

/// Encryption of one file chunk (protocol v2).
///
/// Each chunk is its own AES-256-GCM message with a random nonce. The
/// associated data binds it to its file, its position and whether it is the
/// last one, so chunks can't be reordered, moved to another file, or cut
/// off early without the receiver noticing. See
/// `docs/transport/protocol.md#46-file-transfer-v2`.
///
/// Sealed chunk layout: `nonce (12) ‖ ciphertext ‖ mac (16)`.
///
/// This is the pure-Dart implementation (`package:cryptography`): the
/// reference, and the fallback when [NativeChunkCipher] can't load. Both
/// produce and accept exactly the same bytes.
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

/// [ChunkCipher] on BoringSSL (`package:webcrypto`), which uses the CPU's
/// AES instructions: many times faster than the pure-Dart code, which
/// capped transfers at a few MB/s on phones. Same algorithm, same layout,
/// so it talks to devices that still use the Dart code.
final class NativeChunkCipher {
  NativeChunkCipher._(this._key);

  final wc.AesGcmSecretKey _key;

  /// The native cipher for [keyBytes], or null if BoringSSL isn't
  /// available on this device or build. Before it's used, one chunk is
  /// sealed natively and opened with [ChunkCipher], and the other way
  /// round, so a library that misbehaves is never used either.
  static Future<NativeChunkCipher?> tryCreate(List<int> keyBytes) async {
    try {
      final native = NativeChunkCipher._(
        await wc.AesGcmSecretKey.importRawKey(keyBytes),
      );
      final key = SecretKey(keyBytes);
      final probe = Uint8List.fromList(List.generate(100, (i) => i));
      const id = 'self-check';
      final a = await native.seal(probe, fileId: id, index: 1, last: true);
      final b = await ChunkCipher.seal(
        key,
        probe,
        fileId: id,
        index: 1,
        last: true,
      );
      final viaDart = await ChunkCipher.open(
        key,
        a,
        fileId: id,
        index: 1,
        last: true,
      );
      final viaNative = await native.open(b, fileId: id, index: 1, last: true);
      if (!_same(viaDart, probe) || !_same(viaNative, probe)) return null;
      return native;
    } catch (_) {
      // Missing library (unsupported platform, test without native
      // assets) or any other failure: the Dart code takes over.
      return null;
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<Uint8List> seal(
    Uint8List plain, {
    required String fileId,
    required int index,
    required bool last,
  }) async {
    final nonce = Uint8List(ChunkCipher.nonceLength);
    wc.fillRandomBytes(nonce);
    // BoringSSL returns ciphertext ‖ mac: prefixed with the nonce, that is
    // the sealed chunk layout.
    final body = await _key.encryptBytes(
      plain,
      nonce,
      additionalData: ChunkCipher.aad(fileId, index, last: last),
      tagLength: ChunkCipher.macLength * 8,
    );
    return Uint8List(nonce.length + body.length)
      ..setAll(0, nonce)
      ..setAll(nonce.length, body);
  }

  /// Throws if the chunk was modified, belongs to another file or
  /// position, or was encrypted under another key.
  Future<Uint8List> open(
    Uint8List sealed, {
    required String fileId,
    required int index,
    required bool last,
  }) async {
    if (sealed.length < ChunkCipher.overhead) {
      throw const FormatException('Chunk too short');
    }
    return _key.decryptBytes(
      Uint8List.sublistView(sealed, ChunkCipher.nonceLength),
      Uint8List.sublistView(sealed, 0, ChunkCipher.nonceLength),
      additionalData: ChunkCipher.aad(fileId, index, last: last),
      tagLength: ChunkCipher.macLength * 8,
    );
  }
}

/// Runs [ChunkCipher] on a background isolate, so encrypting a large file
/// doesn't block the UI. One worker per connection; requests are answered
/// in order.
class ChunkCipherWorker {
  ChunkCipherWorker._(
    this._isolate,
    this._send,
    this._replies, {
    required this.isNative,
  });

  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _replies;
  final Map<int, Completer<Uint8List>> _pending = {};
  int _next = 0;
  bool _closed = false;

  /// True when chunks are encrypted by BoringSSL ([NativeChunkCipher]),
  /// false when by the pure-Dart fallback.
  final bool isNative;

  /// Starts a worker for [keyBytes]. It uses [NativeChunkCipher] when it
  /// loads, else [ChunkCipher]; [allowNative] false forces the Dart code
  /// (tests).
  static Future<ChunkCipherWorker> start(
    List<int> keyBytes, {
    bool allowNative = true,
  }) async {
    final replies = ReceivePort();
    final isolate = await Isolate.spawn(_main, (
      replies.sendPort,
      Uint8List.fromList(keyBytes),
      allowNative,
    ), debugName: 'airchat-chunk-cipher');
    final it = StreamIterator<Object?>(replies);
    await it.moveNext();
    final (send, native) = it.current! as (SendPort, bool);
    final worker = ChunkCipherWorker._(
      isolate,
      send,
      replies,
      isNative: native,
    );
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

  static Future<void> _main((SendPort, Uint8List, bool) args) async {
    final (reply, keyBytes, allowNative) = args;
    final key = SecretKey(keyBytes);
    final native = allowNative
        ? await NativeChunkCipher.tryCreate(keyBytes)
        : null;
    final requests = ReceivePort();
    reply.send((requests.sendPort, native != null));
    await for (final msg in requests) {
      final (seq, seal, data, fileId, index, last) =
          msg as (int, bool, TransferableTypedData, String, int, bool);
      try {
        final bytes = data.materialize().asUint8List();
        final out = native != null
            ? seal
                  ? await native.seal(
                      bytes,
                      fileId: fileId,
                      index: index,
                      last: last,
                    )
                  : await native.open(
                      bytes,
                      fileId: fileId,
                      index: index,
                      last: last,
                    )
            : seal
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
