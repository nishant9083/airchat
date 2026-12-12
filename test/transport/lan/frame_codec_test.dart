import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<Frame>> decodeChunks(List<List<int>> chunks) =>
    const FrameDecoder().bind(Stream.fromIterable(chunks)).toList();

void main() {
  test('encodes type, big-endian length and payload', () {
    expect(encodeFrame(FrameType.chatMessage, [0xAA, 0xBB]), [
      0x02,
      0,
      0,
      0,
      2,
      0xAA,
      0xBB,
    ]);
    expect(encodeFrame(FrameType.fileEnd, const []), [0x05, 0, 0, 0, 0]);
  });

  test('decodes several frames delivered in one chunk', () async {
    final bytes = [
      ...encodeFrame(1, [1]),
      ...encodeFrame(2, [2, 2]),
      ...encodeFrame(5, const []),
    ];
    final frames = await decodeChunks([bytes]);
    expect(frames.map((f) => f.type), [1, 2, 5]);
    expect(frames[1].payload, [2, 2]);
    expect(frames[2].payload, isEmpty);
  });

  test('decodes a frame split at every possible byte boundary', () async {
    final frame = encodeFrame(4, List<int>.generate(300, (i) => i % 256));
    for (var cut = 1; cut < frame.length; cut++) {
      final frames = await decodeChunks([
        frame.sublist(0, cut),
        frame.sublist(cut),
      ]);
      expect(frames, hasLength(1), reason: 'cut at $cut');
      expect(frames.single.payload, frame.sublist(5));
    }
  });

  test('round-trips random frames over random chunking', () async {
    final rnd = Random(42);
    final sent = List.generate(
      200,
      (_) => (
        rnd.nextInt(6) + 1,
        Uint8List.fromList(
          List.generate(rnd.nextInt(5000), (_) => rnd.nextInt(256)),
        ),
      ),
    );
    final wire = BytesBuilder();
    for (final (type, payload) in sent) {
      wire.add(encodeFrame(type, payload));
    }
    final all = wire.takeBytes();
    final chunks = <List<int>>[];
    for (var i = 0; i < all.length;) {
      final n = min(rnd.nextInt(9000) + 1, all.length - i);
      chunks.add(all.sublist(i, i + n));
      i += n;
    }

    final got = await decodeChunks(chunks);
    expect(got, hasLength(sent.length));
    for (var i = 0; i < sent.length; i++) {
      expect(got[i].type, sent[i].$1);
      expect(got[i].payload, sent[i].$2);
    }
  });

  test('rejects a frame larger than maxFramePayload', () async {
    final header = ByteData(5)
      ..setUint8(0, 2)
      ..setUint32(1, maxFramePayload + 1);
    await expectLater(
      decodeChunks([header.buffer.asUint8List()]),
      throwsFormatException,
    );
  });

  test('encodeFrame refuses oversized payloads', () {
    expect(
      () => encodeFrame(4, Uint8List(maxFramePayload + 1)),
      throwsArgumentError,
    );
  });
}
