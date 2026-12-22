import 'dart:typed_data';

import 'package:airchat/transport/lan/files/chunk_cipher.dart';
import 'package:airchat/transport/lan/files/file_frames.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SecretKey key;
  final plain = Uint8List.fromList(List.generate(1000, (i) => i % 251));

  setUp(() async => key = await AesGcm.with256bits().newSecretKey());

  Future<Uint8List> seal({
    String id = 'f1',
    int index = 3,
    bool last = false,
  }) => ChunkCipher.seal(key, plain, fileId: id, index: index, last: last);

  test('a chunk round-trips and carries the expected overhead', () async {
    final sealed = await seal();
    expect(sealed.length, plain.length + ChunkCipher.overhead);
    final opened = await ChunkCipher.open(
      key,
      sealed,
      fileId: 'f1',
      index: 3,
      last: false,
    );
    expect(opened, plain);
  });

  test('two seals of the same chunk differ (fresh nonce)', () async {
    expect(await seal(), isNot(await seal()));
  });

  group('opening fails when the chunk is', () {
    Future<void> expectRejected(
      Uint8List sealed, {
      SecretKey? withKey,
      String id = 'f1',
      int index = 3,
      bool last = false,
    }) => expectLater(
      ChunkCipher.open(
        withKey ?? key,
        sealed,
        fileId: id,
        index: index,
        last: last,
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );

    test('moved to another index', () async {
      await expectRejected(await seal(), index: 4);
    });
    test('moved to another file', () async {
      await expectRejected(await seal(), id: 'f2');
    });
    test('falsely marked last (truncation)', () async {
      await expectRejected(await seal(), last: true);
    });
    test('modified', () async {
      final sealed = await seal();
      sealed[20] ^= 1;
      await expectRejected(sealed);
    });
    test('under another key', () async {
      await expectRejected(
        await seal(),
        withKey: await AesGcm.with256bits().newSecretKey(),
      );
    });
  });

  test('too short a chunk is a format error', () {
    expect(
      ChunkCipher.open(key, Uint8List(10), fileId: 'f', index: 0, last: true),
      throwsFormatException,
    );
  });

  test('the worker isolate seals and opens like ChunkCipher', () async {
    final bytes = await key.extractBytes();
    final worker = await ChunkCipherWorker.start(bytes);
    addTearDown(worker.close);

    final results = await Future.wait([
      for (var i = 0; i < 5; i++)
        worker.seal(plain, fileId: 'w', index: i, last: i == 4),
    ]);
    for (var i = 0; i < 5; i++) {
      expect(
        await ChunkCipher.open(
          key,
          results[i],
          fileId: 'w',
          index: i,
          last: i == 4,
        ),
        plain,
      );
    }
    expect(
      await worker.open(results[2], fileId: 'w', index: 2, last: false),
      plain,
    );
    await expectLater(
      worker.open(results[2], fileId: 'w', index: 1, last: false),
      throwsA(anything),
    );
  });

  group('native (BoringSSL)', () {
    late NativeChunkCipher native;

    setUp(() async {
      final loaded = await NativeChunkCipher.tryCreate(await key.extractBytes());
      // Native assets are part of every app and test build on the supported
      // platforms; null here means the fallback would be used everywhere.
      expect(loaded, isNotNull, reason: 'BoringSSL did not load');
      native = loaded!;
    });

    test('opens what the Dart code sealed, and the other way round', () async {
      final fromDart = await seal(id: 'x', index: 7, last: true);
      expect(
        await native.open(fromDart, fileId: 'x', index: 7, last: true),
        plain,
      );
      final fromNative = await native.seal(
        plain,
        fileId: 'x',
        index: 7,
        last: true,
      );
      expect(fromNative.length, plain.length + ChunkCipher.overhead);
      expect(
        await ChunkCipher.open(
          key,
          fromNative,
          fileId: 'x',
          index: 7,
          last: true,
        ),
        plain,
      );
    });

    test('two seals of the same chunk differ (fresh nonce)', () async {
      final a = await native.seal(plain, fileId: 'f', index: 0, last: false);
      final b = await native.seal(plain, fileId: 'f', index: 0, last: false);
      expect(a, isNot(b));
    });

    test('rejects a moved, truncated or modified chunk', () async {
      final sealed = await seal();
      for (final (id, index, last) in [
        ('f1', 4, false),
        ('f2', 3, false),
        ('f1', 3, true),
      ]) {
        await expectLater(
          native.open(sealed, fileId: id, index: index, last: last),
          throwsA(anything),
        );
      }
      sealed[20] ^= 1;
      await expectLater(
        native.open(sealed, fileId: 'f1', index: 3, last: false),
        throwsA(anything),
      );
      expect(
        native.open(Uint8List(10), fileId: 'f', index: 0, last: true),
        throwsFormatException,
      );
    });

    test('the worker uses it, and can be told not to', () async {
      final bytes = await key.extractBytes();
      final fast = await ChunkCipherWorker.start(bytes);
      addTearDown(fast.close);
      final slow = await ChunkCipherWorker.start(bytes, allowNative: false);
      addTearDown(slow.close);
      expect(fast.isNative, isTrue);
      expect(slow.isNative, isFalse);
      final sealed = await fast.seal(plain, fileId: 'w', index: 0, last: true);
      expect(
        await slow.open(sealed, fileId: 'w', index: 0, last: true),
        plain,
      );
    });
  });

  group('FileChunk frame', () {
    test('encodes and decodes', () {
      final chunk = FileChunk(
        fileId: '0193f2a1-id',
        index: 70000,
        last: true,
        sealed: Uint8List.fromList([1, 2, 3, 4]),
      );
      final decoded = FileChunk.decode(chunk.encode());
      expect(decoded.fileId, chunk.fileId);
      expect(decoded.index, 70000);
      expect(decoded.last, isTrue);
      expect(decoded.sealed, [1, 2, 3, 4]);
    });

    test('rejects malformed payloads', () {
      expect(() => FileChunk.decode(Uint8List(0)), throwsFormatException);
      expect(
        () => FileChunk.decode(Uint8List.fromList([10, 1, 2])),
        throwsFormatException,
      );
      expect(
        () => FileChunk.decode(Uint8List.fromList([0, 0, 0, 0, 0, 0])),
        throwsFormatException,
      );
    });

    test('refuses an empty or oversized id', () {
      expect(
        () => FileChunk(
          fileId: '',
          index: 0,
          last: false,
          sealed: Uint8List(0),
        ).encode(),
        throwsArgumentError,
      );
      expect(
        () => FileChunk(
          fileId: 'x' * 256,
          index: 0,
          last: false,
          sealed: Uint8List(0),
        ).encode(),
        throwsArgumentError,
      );
    });
  });
}
