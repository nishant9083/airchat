import 'dart:convert';
import 'dart:typed_data';

/// Payload of a `FILE_CHUNK` frame (protocol v2):
///
/// ```
/// idLength (u8) ‖ fileId (UTF-8) ‖ index (u32 BE) ‖ flags (u8) ‖ sealed chunk
/// ```
///
/// Flag bit 0 marks the last chunk. The sealed chunk is from
/// [ChunkCipher.seal]; id, index and the last flag are also bound into its
/// associated data, so changing them here makes decryption fail.
class FileChunk {
  const FileChunk({
    required this.fileId,
    required this.index,
    required this.last,
    required this.sealed,
  });

  final String fileId;
  final int index;
  final bool last;
  final Uint8List sealed;

  Uint8List encode() {
    final id = utf8.encode(fileId);
    if (id.isEmpty || id.length > 255) {
      throw ArgumentError.value(fileId, 'fileId', 'must be 1–255 bytes');
    }
    final out = Uint8List(1 + id.length + 5 + sealed.length);
    out[0] = id.length;
    out.setRange(1, 1 + id.length, id);
    ByteData.sublistView(out).setUint32(1 + id.length, index);
    out[1 + id.length + 4] = last ? 1 : 0;
    out.setRange(1 + id.length + 5, out.length, sealed);
    return out;
  }

  /// Throws [FormatException] for a malformed payload.
  static FileChunk decode(Uint8List data) {
    if (data.isEmpty) throw const FormatException('Empty chunk frame');
    final idLength = data[0];
    final headerLength = 1 + idLength + 5;
    if (idLength == 0 || data.length < headerLength) {
      throw const FormatException('Truncated chunk frame');
    }
    return FileChunk(
      fileId: utf8.decode(Uint8List.sublistView(data, 1, 1 + idLength)),
      index: ByteData.sublistView(data).getUint32(1 + idLength),
      last: data[1 + idLength + 4] & 1 == 1,
      sealed: Uint8List.sublistView(data, headerLength),
    );
  }
}
