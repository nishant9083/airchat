import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:cryptography/dart.dart';
import 'package:path/path.dart' as p;

/// What the receiver remembers about a file it hasn't finished receiving,
/// so the transfer can resume after a dropped connection or a restart.
class PartialFile {
  PartialFile({
    required this.peerId,
    required this.fileId,
    required this.fileName,
    required this.fileSize,
    required this.fileType,
    required this.chunkSize,
    required this.fingerprint,
    required this.outPath,
    required this.dataPath,
    required this.metaPath,
    this.done = false,
  });

  final String peerId;
  final String fileId;
  final String fileName;
  final int fileSize;
  final String fileType;
  final int chunkSize;

  /// From the sender (size and modification time). A different value on a
  /// resume means the file changed, so the partial data is discarded.
  final String fingerprint;

  /// Where the finished file will be saved (inside `received_files`).
  String outPath;

  /// Decrypted data received so far.
  final String dataPath;
  final String metaPath;

  /// The file was received completely and moved to [outPath]. Kept as a
  /// small marker so a repeated offer (the sender missed the end) is
  /// answered with "already have it" instead of starting over.
  final bool done;

  Map<String, Object> toJson() => {
    'peerId': peerId,
    'fileId': fileId,
    'fileName': fileName,
    'fileSize': fileSize,
    'fileType': fileType,
    'chunkSize': chunkSize,
    'fingerprint': fingerprint,
    'outPath': outPath,
    if (done) 'done': true,
  };
}

/// Keeps partially received files in `<files>/.partial/`, one data file and
/// one JSON sidecar per transfer, keyed by sender and file id.
class PartialStore {
  PartialStore(this.dir);

  /// The `.partial` folder.
  final String dir;

  /// File-name-safe key: ids come from the peer, so they are hashed rather
  /// than used in paths.
  String _key(String peerId, String fileId) {
    final hash = const DartSha256()
        .hashSync(utf8.encode('$peerId\u0000$fileId'))
        .bytes;
    return [
      for (final b in hash.take(16)) b.toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// Returns the partial for this transfer, or null if there is none or it
  /// is unreadable.
  Future<PartialFile?> find(String peerId, String fileId) async {
    final key = _key(peerId, fileId);
    final meta = File(p.join(dir, '$key.json'));
    if (!await meta.exists()) return null;
    try {
      final m = jsonDecode(await meta.readAsString()) as Map<String, dynamic>;
      if (m['peerId'] != peerId || m['fileId'] != fileId) return null;
      return PartialFile(
        peerId: peerId,
        fileId: fileId,
        fileName: m['fileName'] as String,
        fileSize: m['fileSize'] as int,
        fileType: m['fileType'] as String,
        chunkSize: m['chunkSize'] as int,
        fingerprint: m['fingerprint'] as String,
        outPath: m['outPath'] as String,
        dataPath: p.join(dir, '$key.part'),
        metaPath: meta.path,
        done: m['done'] == true,
      );
    } catch (e) {
      log('Ignoring unreadable partial ${meta.path}: $e');
      return null;
    }
  }

  /// Starts a new partial (replacing any old one for the same transfer).
  Future<PartialFile> create({
    required String peerId,
    required String fileId,
    required String fileName,
    required int fileSize,
    required String fileType,
    required int chunkSize,
    required String fingerprint,
    required String outPath,
  }) async {
    await Directory(dir).create(recursive: true);
    final key = _key(peerId, fileId);
    final partial = PartialFile(
      peerId: peerId,
      fileId: fileId,
      fileName: fileName,
      fileSize: fileSize,
      fileType: fileType,
      chunkSize: chunkSize,
      fingerprint: fingerprint,
      outPath: outPath,
      dataPath: p.join(dir, '$key.part'),
      metaPath: p.join(dir, '$key.json'),
    );
    await File(partial.dataPath).writeAsBytes(const [], flush: true);
    await File(
      partial.metaPath,
    ).writeAsString(jsonEncode(partial.toJson()), flush: true);
    return partial;
  }

  /// Bytes that can be kept: whole chunks only (a chunk cut off by a crash
  /// is dropped and sent again). Truncates the data file to that length.
  Future<int> resumableBytes(PartialFile partial) async {
    final data = File(partial.dataPath);
    if (!await data.exists()) return 0;
    final length = await data.length();
    final keep = length - length % partial.chunkSize;
    if (keep != length) {
      final raf = await data.open(mode: FileMode.append);
      await raf.truncate(keep);
      await raf.close();
    }
    return keep;
  }

  /// Replaces the partial with a "done" marker (the data file has already
  /// been moved to [PartialFile.outPath]).
  Future<void> markDone(PartialFile partial) async {
    final marker = PartialFile(
      peerId: partial.peerId,
      fileId: partial.fileId,
      fileName: partial.fileName,
      fileSize: partial.fileSize,
      fileType: partial.fileType,
      chunkSize: partial.chunkSize,
      fingerprint: partial.fingerprint,
      outPath: partial.outPath,
      dataPath: partial.dataPath,
      metaPath: partial.metaPath,
      done: true,
    );
    await File(
      partial.metaPath,
    ).writeAsString(jsonEncode(marker.toJson()), flush: true);
    final data = File(partial.dataPath);
    if (await data.exists()) await data.delete();
  }

  Future<void> delete(PartialFile partial) async {
    for (final path in [partial.dataPath, partial.metaPath]) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } on FileSystemException catch (e) {
        log('Could not delete $path: $e');
      }
    }
  }

  /// Deletes partials not touched for [maxAge], so abandoned transfers
  /// don't use storage forever.
  Future<void> purgeOlderThan(Duration maxAge) async {
    final folder = Directory(dir);
    if (!await folder.exists()) return;
    final cutoff = DateTime.now().subtract(maxAge);
    await for (final entity in folder.list()) {
      if (entity is! File) continue;
      try {
        if ((await entity.lastModified()).isBefore(cutoff)) {
          await entity.delete();
        }
      } on FileSystemException catch (e) {
        log('Could not purge ${entity.path}: $e');
      }
    }
  }
}
