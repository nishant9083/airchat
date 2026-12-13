import 'dart:async';
import 'dart:typed_data';

/// Framing for the AirChat TCP stream (protocols v1 and v2).
///
/// Each frame is `[type: u8][length: u32 big-endian][payload: length bytes]`.
/// See `docs/transport/protocol.md` for the frame types and payloads.
abstract final class FrameType {
  static const int connInit = 0x01;
  static const int chatMessage = 0x02;
  static const int fileHeader = 0x03;
  static const int fileData = 0x04;
  static const int fileEnd = 0x05;
  static const int keyHandshake = 0x06;

  /// Protocol v2 keepalive. Only sent to peers that announced v2.
  static const int ping = 0x07;
  static const int pong = 0x08;

  /// Protocol v2 key confirmation: sent after a side has accepted the
  /// peer's identity and derived the key. A connection is ready only once
  /// both sides have received the other's READY.
  static const int ready = 0x09;

  /// Protocol v2 file transfer: encrypted offer and answer, sealed chunks,
  /// cancel. See `docs/transport/protocol.md#46-file-transfer-v2`.
  static const int fileOffer = 0x0A;
  static const int fileAccept = 0x0B;
  static const int fileChunk = 0x0C;
  static const int fileCancel = 0x0D;
}

const int frameHeaderLength = 5;

/// Largest payload accepted from a peer. File data arrives in 64 KiB chunks,
/// so anything bigger is malformed or hostile; without a cap one bogus length
/// field would make us buffer up to 4 GiB.
const int maxFramePayload = 16 * 1024 * 1024;

class Frame {
  const Frame(this.type, this.payload);

  final int type;
  final Uint8List payload;

  @override
  String toString() => 'Frame(type: $type, ${payload.length} bytes)';
}

/// Encodes one frame into a single buffer, ready for `Socket.add`.
Uint8List encodeFrame(int type, List<int> payload) {
  if (payload.length > maxFramePayload) {
    throw ArgumentError.value(
      payload.length,
      'payload',
      'exceeds maxFramePayload',
    );
  }
  final out = Uint8List(frameHeaderLength + payload.length);
  ByteData.sublistView(out)
    ..setUint8(0, type)
    ..setUint32(1, payload.length);
  out.setRange(frameHeaderLength, out.length, payload);
  return out;
}

/// Splits a raw byte stream into [Frame]s.
///
/// Incoming chunks are queued without being copied, and each payload is
/// copied once. The v1.0 decoder re-copied the whole buffer for every frame
/// (`buffer.sublist`), so receiving got slower the more data was waiting.
///
/// Emits a [FormatException] error and closes if a frame exceeds
/// [maxFramePayload].
class FrameDecoder extends StreamTransformerBase<List<int>, Frame> {
  const FrameDecoder();

  @override
  Stream<Frame> bind(Stream<List<int>> stream) {
    return Stream<Frame>.eventTransformed(stream, _FrameSink.new);
  }
}

class _FrameSink implements EventSink<List<int>> {
  _FrameSink(this._out);

  final EventSink<Frame> _out;
  final _ChunkQueue _queue = _ChunkQueue();
  bool _failed = false;

  @override
  void add(List<int> data) {
    if (_failed) return;
    _queue.push(data is Uint8List ? data : Uint8List.fromList(data));
    while (_queue.length >= frameHeaderLength) {
      final header = _queue.peek(frameHeaderLength);
      final type = header[0];
      final length = ByteData.sublistView(header).getUint32(1);
      if (length > maxFramePayload) {
        _failed = true;
        _out
          ..addError(FormatException('Frame payload too large: $length bytes'))
          ..close();
        return;
      }
      if (_queue.length < frameHeaderLength + length) return;
      _queue.skip(frameHeaderLength);
      _out.add(Frame(type, _queue.take(length)));
    }
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _out.addError(error, stackTrace);

  @override
  void close() {
    if (!_failed) _out.close();
  }
}

/// FIFO of byte chunks that supports reading across chunk boundaries.
class _ChunkQueue {
  final List<Uint8List> _chunks = [];
  int _offset = 0; // read position inside _chunks.first
  int length = 0;

  void push(Uint8List chunk) {
    if (chunk.isEmpty) return;
    _chunks.add(chunk);
    length += chunk.length;
  }

  /// Copies the next [n] bytes without consuming them.
  Uint8List peek(int n) => _copy(n, consume: false);

  /// Removes and returns the next [n] bytes.
  Uint8List take(int n) => _copy(n, consume: true);

  void skip(int n) => _copy(n, consume: true, collect: false);

  Uint8List _copy(int n, {required bool consume, bool collect = true}) {
    assert(n <= length);
    final out = collect ? Uint8List(n) : Uint8List(0);
    var written = 0;
    var chunkIndex = 0;
    var offset = _offset;
    while (written < n) {
      final chunk = _chunks[chunkIndex];
      final count = (chunk.length - offset).clamp(0, n - written);
      if (collect) out.setRange(written, written + count, chunk, offset);
      written += count;
      offset += count;
      if (offset == chunk.length) {
        chunkIndex++;
        offset = 0;
      }
    }
    if (consume) {
      _chunks.removeRange(0, chunkIndex);
      _offset = offset;
      length -= n;
    }
    return out;
  }
}
