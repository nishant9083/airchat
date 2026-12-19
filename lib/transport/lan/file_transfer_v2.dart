part of 'lan_connection_service.dart';

/// Protocol v2 file transfer: streamed, chunk-by-chunk encryption with
/// resume. See `docs/transport/protocol.md#46-file-transfer-v2`.
///
/// ```
/// sender                                   receiver
///   FILE_OFFER  {id, name, size, ...}  ──▶  find or create a partial file
///               ◀──  FILE_ACCEPT {id, offset}
///   FILE_CHUNK  index = offset/chunk   ──▶  decrypt, append
///   ...
///   FILE_CHUNK  last                   ──▶  move into received_files
///               ◀──  FILE_ACCEPT {id, offset: size, done: true}
/// ```
///
/// If the connection drops, the receiver keeps the partial file and the
/// sender reports [TransferInterrupted]; the next offer for the same id
/// continues at the receiver's offset.
extension _FileTransferV2 on LanConnectionService {
  static const int chunkSize = 64 * 1024;

  /// Offers larger than this are refused.
  static const int maxFileSize = 64 * 1024 * 1024 * 1024;

  static const Duration acceptTimeout = Duration(seconds: 30);

  /// How long the sender waits, after the last chunk, for the receiver to
  /// confirm it saved the file.
  static const Duration completeTimeout = Duration(seconds: 60);

  /// Partial files untouched for this long are deleted at startup.
  static const Duration partialMaxAge = Duration(days: 7);

  Future<PartialStore> _partials() async =>
      PartialStore(p.join(await receivedFilesDir(), '.partial'));

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  Future<void> _transmitFileV2(
    _PeerConnection conn,
    String id,
    String filePath, {
    String? fileName,
    required String fileType,
    String? caption,
  }) async {
    final key = '${conn.hashCode}:out:$id';
    final file = File(filePath);
    RandomAccessFile? raf;
    final accepted = Completer<_Accept>();
    final completed = Completer<_Accept>();
    // Either may fail (connection closed, cancelled) before it is awaited.
    accepted.future.ignore();
    completed.future.ignore();
    conn.pendingAccepts[id] = accepted;
    try {
      // Cancelled while it waited behind another file.
      if (conn.canceledOut.remove(id)) throw TransferCanceled(id);
      if (!await file.exists()) {
        throw FileSystemException('File not found', filePath);
      }
      final stat = await file.stat();
      final size = stat.size;
      await _sendSealed(conn, FrameType.fileOffer, {
        'id': id,
        'fileName': fileName ?? p.basename(filePath),
        'fileSize': size,
        'fileType': fileType,
        'chunkSize': chunkSize,
        'fingerprint': '$size:${stat.modified.millisecondsSinceEpoch}',
        'caption': ?caption,
      });
      final (:offset, :done) = await accepted.future.timeout(acceptTimeout);
      if (done) {
        // The receiver already has it (an earlier attempt finished but our
        // side never saw the end).
        _emitProgress(key, id, 1.0, TransferStatus.success, force: true);
        return;
      }
      if (offset < 0 ||
          offset > size ||
          offset % chunkSize != 0 ||
          (offset == size && size > 0)) {
        throw StateError('Invalid resume offset $offset for $size bytes');
      }
      if (offset > 0) log('Resuming $id at $offset of $size bytes');
      // The next FILE_ACCEPT (or FILE_CANCEL) for this id ends the transfer.
      conn.pendingAccepts[id] = completed;

      final worker = await conn.cipherWorker();
      raf = await file.open();
      await raf.setPosition(offset);
      final chunks = size == 0 ? 1 : (size + chunkSize - 1) ~/ chunkSize;
      for (var index = offset ~/ chunkSize; index < chunks; index++) {
        if (!_all.contains(conn)) {
          throw const TransferInterrupted('connection closed');
        }
        // Cancelled by either side (or the connection closed).
        if (conn.canceledOut.contains(id)) {
          if (!completed.isCompleted) {
            completed.completeError(TransferCanceled(id));
          }
          break;
        }
        if (completed.isCompleted) break;
        final plain = await raf.read(chunkSize);
        final last = index == chunks - 1;
        final sealed = await worker.seal(
          plain,
          fileId: id,
          index: index,
          last: last,
        );
        conn.sendFrame(
          FrameType.fileChunk,
          FileChunk(
            fileId: id,
            index: index,
            last: last,
            sealed: sealed,
          ).encode(),
        );
        // Bounded memory, and progress reflects what was actually sent.
        await conn.socket.flush();
        final sent = last ? size : (index + 1) * chunkSize;
        _emitProgress(
          key,
          id,
          size == 0 ? 1.0 : sent / size,
          TransferStatus.inProgress,
        );
      }
      // Sent is not saved: wait until the receiver confirms.
      final saved = await completed.future.timeout(completeTimeout);
      if (!saved.done || saved.offset != size) {
        throw StateError('Receiver confirmed ${saved.offset} of $size bytes');
      }
      _emitProgress(key, id, 1.0, TransferStatus.success, force: true);
    } on TransferCanceled {
      log('Sending $id cancelled');
      // Tell the receiver if we cancelled it (not if it cancelled us).
      if (conn.canceledOut.remove(id) && _all.contains(conn)) {
        try {
          await _sendSealed(conn, FrameType.fileCancel, {'id': id});
        } catch (_) {}
      }
      _emitProgress(key, id, null, TransferStatus.canceled, force: true);
      rethrow;
    } catch (e) {
      final interrupted =
          e is TransferInterrupted ||
          e is SocketException ||
          !_all.contains(conn);
      if (interrupted) {
        log('Sending $id paused: $e');
        _emitProgress(key, id, null, TransferStatus.paused, force: true);
        if (e is TransferInterrupted) rethrow;
        throw TransferInterrupted('$e');
      }
      log('Sending $filePath failed: $e');
      _emitProgress(key, id, null, TransferStatus.failed, force: true);
      rethrow;
    } finally {
      conn.pendingAccepts.remove(id);
      await raf?.close();
    }
  }

  // ---------------------------------------------------------------------------
  // Receiving
  // ---------------------------------------------------------------------------

  Future<bool> _onFileOffer(_PeerConnection conn, Uint8List payload) async {
    final offer = await _openSealed(conn, payload);
    final id = offer['id'];
    final size = offer['fileSize'];
    final name = offer['fileName'];
    final type = offer['fileType'];
    final chunk = offer['chunkSize'];
    final fingerprint = offer['fingerprint'];
    if (id is! String ||
        id.isEmpty ||
        id.length > 128 ||
        size is! int ||
        size < 0 ||
        size > maxFileSize ||
        name is! String ||
        type is! String ||
        chunk != chunkSize ||
        fingerprint is! String) {
      log('Refusing malformed file offer from ${conn.peerId}');
      return false;
    }
    final peerId = conn.peerId!;

    // A new offer replaces an unfinished one (the sender restarted).
    for (final other in conn.incomingV2.values.toList()) {
      await _pauseIncoming(other);
    }
    // The same file may still be arriving on the connection this one
    // replaced: that connection is closing but can still be saving chunks
    // that reached it before it dropped. Stop it, and let it finish the
    // chunk in hand, before measuring what's on disk; otherwise both would
    // write to the file. Quietly: the transfer carries on here.
    final stale = _receivingV2[_receivingKey(peerId, id)];
    if (stale != null) await _pauseIncoming(stale, quiet: true);

    final store = await _partials();
    var partial = await store.find(peerId, id);
    if (partial != null && partial.done) {
      await _sendSealed(conn, FrameType.fileAccept, {
        'id': id,
        'offset': size,
        'done': true,
      });
      return true;
    }
    var offset = 0;
    if (partial != null &&
        partial.fileSize == size &&
        partial.fingerprint == fingerprint &&
        partial.chunkSize == chunkSize) {
      offset = await store.resumableBytes(partial);
    } else {
      if (partial != null) await store.delete(partial);
      final outDir = Directory(
        p.join(
          await receivedFilesDir(),
          MediaFolder.of(type, fileName: name).path(),
        ),
      );
      await outDir.create(recursive: true);
      partial = await store.create(
        peerId: peerId,
        fileId: id,
        // Untrusted: sanitized, so the output stays inside its folder.
        fileName: name,
        fileSize: size,
        fileType: type,
        chunkSize: chunkSize,
        fingerprint: fingerprint,
        outPath: await uniqueFilePath(outDir.path, name),
      );
    }

    final raf = await File(partial.dataPath).open(mode: FileMode.append);
    final incoming = _IncomingFileV2(conn, partial, raf, received: offset);
    conn.incomingV2[id] = incoming;
    _receivingV2[_receivingKey(peerId, id)] = incoming;

    _fileController.add({
      'type': 'file',
      'from': peerId,
      'name': conn.peerName,
      'fileName': p.basename(partial.outPath),
      'filePath': partial.outPath,
      'fileSize': size,
      'fileType': type,
      'timestamp': id,
      // Optional text sent with the file; checked by ChatService.
      if (offer['caption'] case final String caption) 'caption': caption,
    });
    _emitProgress(
      incoming.progressKey,
      id,
      size == 0 ? 0.0 : offset / size,
      TransferStatus.inProgress,
      force: true,
    );
    await _sendSealed(conn, FrameType.fileAccept, {'id': id, 'offset': offset});
    return true;
  }

  Future<bool> _onFileChunk(_PeerConnection conn, Uint8List payload) async {
    final chunk = FileChunk.decode(payload);
    final incoming = conn.incomingV2[chunk.fileId];
    if (incoming == null || incoming.stopped) {
      log('Ignoring chunk for unknown file ${chunk.fileId}');
      return true;
    }
    // Pausing waits for this, so a chunk is either fully saved or not at
    // all when the file is measured for a resume.
    final busy = Completer<void>();
    incoming.busy = busy.future;
    try {
      return await _saveChunk(conn, incoming, chunk);
    } finally {
      busy.complete();
    }
  }

  Future<bool> _saveChunk(
    _PeerConnection conn,
    _IncomingFileV2 incoming,
    FileChunk chunk,
  ) async {
    final partial = incoming.partial;
    final expectedLast = incoming.nextIndex == incoming.chunkCount - 1;
    try {
      if (chunk.index != incoming.nextIndex || chunk.last != expectedLast) {
        throw StateError(
          'Chunk ${chunk.index} (last: ${chunk.last}) out of order, '
          'expected ${incoming.nextIndex}',
        );
      }
      final worker = await conn.cipherWorker();
      final plain = await worker.open(
        chunk.sealed,
        fileId: chunk.fileId,
        index: chunk.index,
        last: chunk.last,
      );
      final expectedLength = chunk.last
          ? partial.fileSize - chunk.index * partial.chunkSize
          : partial.chunkSize;
      if (plain.length != expectedLength) {
        throw StateError(
          'Chunk ${chunk.index} has ${plain.length} bytes, '
          'expected $expectedLength',
        );
      }
      await debugBeforeChunkSave?.call(chunk.fileId, chunk.index);
      await incoming.raf.writeFrom(plain);
      incoming
        ..received += plain.length
        ..nextIndex += 1;
      debugOnChunkWritten?.call(chunk.fileId, chunk.index);
    } catch (e) {
      log('Rejecting file ${chunk.fileId}: $e');
      await _failIncoming(incoming, notifySender: true);
      return true;
    }

    if (!chunk.last) {
      _emitProgress(
        incoming.progressKey,
        chunk.fileId,
        incoming.received / partial.fileSize,
        TransferStatus.inProgress,
      );
      return true;
    }

    // Last chunk: move the file into place.
    _forgetIncoming(incoming);
    await incoming.raf.close();
    final store = await _partials();
    try {
      var out = partial.outPath;
      if (await File(out).exists()) {
        out = await uniqueFilePath(p.dirname(out), p.basename(out));
      }
      await _moveFile(partial.dataPath, out);
      partial.outPath = out;
      await store.markDone(partial);
      await _sendSealed(conn, FrameType.fileAccept, {
        'id': chunk.fileId,
        'offset': partial.fileSize,
        'done': true,
      });
      _emitProgress(
        incoming.progressKey,
        chunk.fileId,
        1.0,
        TransferStatus.success,
        force: true,
        extra: {'filePath': out},
      );
    } catch (e) {
      log('Saving ${partial.outPath} failed: $e');
      await store.delete(partial);
      _emitProgress(
        incoming.progressKey,
        chunk.fileId,
        null,
        TransferStatus.failed,
        force: true,
      );
    }
    return true;
  }

  Future<bool> _onFileAccept(_PeerConnection conn, Uint8List payload) async {
    final m = await _openSealed(conn, payload);
    final id = m['id'];
    final offset = m['offset'];
    if (id is! String || offset is! int) return false;
    final waiting = conn.pendingAccepts[id];
    if (waiting != null && !waiting.isCompleted) {
      waiting.complete((offset: offset, done: m['done'] == true));
    }
    return true;
  }

  Future<bool> _onFileCancel(_PeerConnection conn, Uint8List payload) async {
    final m = await _openSealed(conn, payload);
    final id = m['id'];
    if (id is! String) return false;
    log('Peer cancelled file $id');
    final waiting = conn.pendingAccepts[id];
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(TransferCanceled(id));
    }
    final incoming = _receivingV2[_receivingKey(conn.peerId!, id)];
    if (incoming != null) {
      await _failIncoming(incoming, status: TransferStatus.canceled);
    }
    return true;
  }

  /// Drops a transfer that can't succeed (tampered or out-of-order data)
  /// and deletes what was received.
  Future<void> _failIncoming(
    _IncomingFileV2 incoming, {
    bool notifySender = false,
    int status = TransferStatus.failed,
  }) async {
    final id = incoming.partial.fileId;
    // Tell the sender over the current connection: the one the file came
    // on may be the old, closing one.
    final conn = _established[incoming.partial.peerId] ?? incoming.conn;
    incoming.stopped = true;
    _forgetIncoming(incoming);
    try {
      await incoming.raf.close();
    } catch (_) {}
    await (await _partials()).delete(incoming.partial);
    _emitProgress(incoming.progressKey, id, null, status, force: true);
    if (notifySender) {
      try {
        await _sendSealed(conn, FrameType.fileCancel, {'id': id});
      } catch (_) {}
    }
  }

  /// Keeps what was received so far for a later resume. Waits for a chunk
  /// being saved, so the file holds only whole chunks. [quiet]: no
  /// "paused" event (the transfer is resuming on another connection).
  Future<void> _pauseIncoming(
    _IncomingFileV2 incoming, {
    bool quiet = false,
  }) async {
    incoming.stopped = true;
    _forgetIncoming(incoming);
    await incoming.busy;
    try {
      await incoming.raf.close();
    } catch (_) {}
    if (quiet) return;
    _emitProgress(
      incoming.progressKey,
      incoming.partial.fileId,
      null,
      TransferStatus.paused,
      force: true,
    );
  }

  /// Removes [incoming] from its connection and from [_receivingV2] (only
  /// if they still point at it).
  void _forgetIncoming(_IncomingFileV2 incoming) {
    final id = incoming.partial.fileId;
    if (identical(incoming.conn.incomingV2[id], incoming)) {
      incoming.conn.incomingV2.remove(id);
    }
    final key = _receivingKey(incoming.partial.peerId, id);
    if (identical(_receivingV2[key], incoming)) _receivingV2.remove(key);
  }

  static Future<void> _moveFile(String from, String to) async {
    try {
      await File(from).rename(to);
    } on FileSystemException {
      // Different volume: copy, then delete.
      await File(from).copy(to);
      await File(from).delete();
    }
  }

  // ---------------------------------------------------------------------------
  // Encrypted control messages
  // ---------------------------------------------------------------------------

  Future<void> _sendSealed(
    _PeerConnection conn,
    int frameType,
    Map<String, Object?> message,
  ) async {
    final enc = await conn.crypto!.seal(utf8.encode(jsonEncode(message)));
    conn.sendFrame(frameType, utf8.encode(jsonEncode(enc)));
  }

  Future<Map<String, dynamic>> _openSealed(
    _PeerConnection conn,
    Uint8List payload,
  ) async {
    final plain = await conn.crypto!.open(LanConnectionService._json(payload));
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  }
}

/// A FILE_ACCEPT: where to continue, or [done] when the receiver has the
/// whole file saved.
typedef _Accept = ({int offset, bool done});

String _receivingKey(String peerId, String fileId) => '$peerId/$fileId';

/// A file being received with protocol v2.
class _IncomingFileV2 {
  _IncomingFileV2(this.conn, this.partial, this.raf, {required this.received})
    : nextIndex = received ~/ partial.chunkSize;

  /// The connection it arrives on.
  final _PeerConnection conn;

  /// Set once paused, failed or taken over: later chunks are ignored.
  bool stopped = false;

  /// Completes when no chunk is being saved.
  Future<void> busy = Future.value();

  final PartialFile partial;
  final RandomAccessFile raf;
  int received;
  int nextIndex;

  int get chunkCount => partial.fileSize == 0
      ? 1
      : (partial.fileSize + partial.chunkSize - 1) ~/ partial.chunkSize;

  String get progressKey => 'in2:${partial.peerId}:${partial.fileId}';
}
