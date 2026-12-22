import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/notifications/message_threads.dart';
import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/data/transfer_meter.dart';
import 'package:airchat/shared/emoji/emoji_text.dart';
import 'package:airchat/shared/format/message_format.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// What [ChatService] needs from the network. [ConnectionServiceTransport]
/// is the real one; tests use a fake.
/// The longest caption kept, in characters; longer ones are cut.
const maxCaptionLength = 1024;

/// A caption as stored: trimmed, at most [maxCaptionLength] characters,
/// null when empty or not text (it may come from another device).
String? cleanCaption(Object? caption) {
  if (caption is! String) return null;
  final text = caption.trim();
  if (text.isEmpty) return null;
  return text.length > maxCaptionLength
      ? text.substring(0, maxCaptionLength)
      : text;
}

abstract interface class ChatTransport {
  /// Decrypted chat messages: `from`, `name`, `message`, `type`, `timestamp`.
  Stream<Map<String, dynamic>> get messageEvents;

  /// Incoming file headers: `from`, `name`, `fileName`, `filePath`,
  /// `fileType`, `timestamp`.
  Stream<Map<String, dynamic>> get fileEvents;

  /// Transfer progress: `id`, `progress`, `status` ([TransferStatus]).
  Stream<Map<String, dynamic>> get transferProgress;

  /// [replyTo] is the id of the message this one answers.
  Future<void> sendText(
    String id,
    String peerId,
    String text, {
    String? replyTo,
  });

  /// Sends a reaction, edit or deletion (`type` plus its fields). Throws
  /// unless the peer is connected and speaks protocol v2.
  Future<void> sendAction(String peerId, Map<String, dynamic> action);

  /// [fileType] overrides the kind the receiver is told (by default taken
  /// from the file's extension), e.g. `sticker`. [caption] is text sent with
  /// the file (v2 peers only; older ones get the file alone).
  Future<void> sendFile(
    String id,
    String peerId,
    String filePath,
    String fileName, {
    String? fileType,
    String? caption,
  });

  /// Stops sending or receiving file [id] and drops its partial data. Safe
  /// to call when the peer is offline.
  Future<void> cancelFile(String peerId, String id);

  /// Receipts from v2 peers: `from`, `status` (`delivered` / `read`), `ids`.
  Stream<Map<String, dynamic>> get receipts;

  /// Emits a peer id whenever a connection to it is established.
  Stream<String> get peerConnected;

  bool isConnected(String peerId);

  /// Whether the connected peer sends and accepts receipts (protocol v2).
  bool supportsReceipts(String peerId);

  /// Sends a receipt; a no-op for peers without receipt support.
  Future<void> sendReceipt(String peerId, String status, List<String> ids);

  /// Ask the transport to keep connecting to [peerId] while it has queued
  /// messages.
  void setWanted(String peerId, {required bool wanted});
}

/// How a received file reads in its notification: a voice note, a GIF,
/// or a photo, video, sticker or file, with its caption (or, for files, the
/// file name).
Notice fileNotice(MessageKind kind, {String? fileName, String? caption}) {
  final name = fileName ?? '';
  final text = caption == null ? null : plainMessage(caption);
  return switch (kind) {
    MessageKind.image when name.toLowerCase().endsWith('.gif') => Notice(
      NoticeKind.gif,
      text,
    ),
    MessageKind.image => Notice(NoticeKind.photo, text),
    MessageKind.video => Notice(NoticeKind.video, text),
    MessageKind.audio when isVoiceNoteName(name) => const Notice(
      NoticeKind.voice,
    ),
    MessageKind.audio => Notice(NoticeKind.audio, text ?? fileName),
    MessageKind.sticker => const Notice(NoticeKind.sticker),
    _ => Notice(NoticeKind.file, text ?? fileName),
  };
}

/// UI state the service consults, and how it notifies the user. Kept as
/// callbacks so the data layer does not depend on widgets.
class ChatHooks {
  const ChatHooks({
    this.isChatOpen = _never,
    this.isInForeground = _always,
    this.notifyMessage = _noNotify,
    this.notifyIncomingCall = _noCall,
    this.mediaReceived = _noMedia,
  });

  /// Whether the conversation with this peer is on screen.
  final bool Function(String peerId) isChatOpen;
  final bool Function() isInForeground;

  /// A message or file from [peerId] ([sender] is their name) arrived
  /// while in the background.
  final Future<void> Function(String peerId, String sender, Notice notice)
  notifyMessage;

  /// [peerId] is calling while AirChat is in the background.
  final Future<void> Function(String peerId, String callerName)
  notifyIncomingCall;

  /// A received file finished arriving at [path] (to show photos and videos
  /// in the gallery).
  final Future<void> Function(String path, MessageKind kind) mediaReceived;

  static bool _never(String _) => false;
  static bool _always() => true;
  static Future<void> _noNotify(String _, String _, Notice _) async {}
  static Future<void> _noCall(String _, String _) async {}
  static Future<void> _noMedia(String _, MessageKind _) async {}
}

/// The one place chat history is written: sending, receiving, transfer
/// progress, call logs, read state and deletion.
///
/// Incoming events are handled strictly in order, so a transfer's final
/// status can never be processed before the message it belongs to exists.
class ChatService {
  ChatService({
    required PeerRepository peers,
    required MessageRepository messages,
    required ChatTransport transport,
    required Future<String> Function() filesDir,
    this.hooks = const ChatHooks(),
  }) : _peers = peers,
       _messages = messages,
       _transport = transport,
       _filesDir = filesDir;

  final PeerRepository _peers;
  final MessageRepository _messages;
  final ChatTransport _transport;

  /// The app's files folder; copies of sent files go in its media folders'
  /// `Sent` folders (`MediaFolder`).
  final Future<String> Function() _filesDir;
  ChatHooks hooks;

  /// In-progress updates are saved at most this often per transfer; final
  /// states are always saved.
  static const Duration progressSaveInterval = Duration(milliseconds: 500);

  final List<StreamSubscription<Object>> _subs = [];
  final Map<String, DateTime> _lastProgressSave = {};
  Future<void> _tail = Future.value();

  /// Running outbox flush per peer, and peers to flush again when it ends.
  final Map<String, Future<void>> _flushes = {};

  /// Live speed and time left of running transfers (display only).
  final TransferMeter meter = TransferMeter();

  /// File sizes of running transfers, so the meter needs no query per event.
  final Map<String, int?> _sizes = {};

  /// Transfers cancelled here whose final event hasn't arrived yet.
  final Set<String> _canceled = {};
  final Set<String> _flushAgain = {};

  /// New message ids are UUIDv7: unique and ordered by creation time.
  static String newMessageId() => const Uuid().v7();

  void start() {
    if (_subs.isNotEmpty) return;
    _subs
      ..add(_transport.messageEvents.listen(_enqueue(_onMessage)))
      ..add(_transport.fileEvents.listen(_enqueue(_onFile)))
      ..add(_transport.transferProgress.listen(_enqueue(_onProgress)))
      ..add(_transport.receipts.listen(_enqueue(_onReceipt)))
      ..add(_transport.peerConnected.listen(_onPeerConnected));
    // Ask the transport to reach every peer that still has queued messages
    // or actions.
    unawaited(
      Future.wait([
        _messages.peersWithQueued(),
        _messages.peersWithPendingActions(),
      ]).then((lists) {
        for (final id in lists.expand((ids) => ids).toSet()) {
          _transport.setWanted(id, wanted: true);
        }
      }),
    );
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _tail;
    await Future.wait(_flushes.values);
    await meter.dispose();
  }

  /// Resolves once every event received so far has been stored. For tests.
  Future<void> get idle => _tail;

  void Function(Map<String, dynamic>) _enqueue(
    Future<void> Function(Map<String, dynamic>) handler,
  ) {
    return (event) {
      _tail = _tail.then((_) async {
        try {
          await handler(event);
        } catch (e, st) {
          log('Failed to store event $event', error: e, stackTrace: st);
        }
      });
    };
  }

  // ---------------------------------------------------------------------------
  // Incoming
  // ---------------------------------------------------------------------------

  Future<void> _onMessage(Map<String, dynamic> event) async {
    final peerId = event['from'] as String?;
    if (peerId == null) return;
    final name = event['name'] as String?;
    final text = event['message'] as String? ?? '';

    switch (event['type']) {
      case 'reaction':
        return _onReaction(peerId, event);
      case 'edit':
        return _onEdit(peerId, event);
      case 'delete':
        return _onDelete(peerId, event);
    }

    final type = event['type'];
    if (type != null && type != 'message' && type != 'call') {
      // A message kind this version doesn't know (or call_signal, handled by
      // ConnectionService): never store it as text.
      return;
    }
    if (type == 'call') {
      // Signalling only; ConnectionService turns it into call events and the
      // call log is written when the call ends.
      if (text == '__CALL_INVITE__' && !hooks.isInForeground()) {
        await hooks.notifyIncomingCall(peerId, name ?? 'Unknown');
      }
      return;
    }

    final id = '${event['timestamp'] ?? newMessageId()}';
    final seen = _isSeen(peerId);
    await _peers.recordSeen(peerId, displayName: name);
    final existing = await _messages.find(peerId, id);
    if (existing == null) {
      await _messages.insert(
        MessagesCompanion.insert(
          peerId: peerId,
          id: id,
          outgoing: false,
          kind: MessageKind.text,
          body: Value(text),
          createdAt: DateTime.now(),
          delivery: DeliveryStatus.received,
          isRead: Value(seen),
          replyToId: Value(_shortId(event['replyTo'])),
        ),
      );
      if (!hooks.isInForeground()) {
        await hooks.notifyMessage(
          peerId,
          name ?? 'New message',
          Notice.text(plainMessage(text)),
        );
      }
    }
    // Acknowledge duplicates too: the sender resends until it gets a receipt.
    await _receipt(peerId, [id], read: existing?.isRead ?? seen);
  }

  /// Message ids from the network are opaque strings; anything else, or an
  /// absurdly long one, is ignored.
  static String? _shortId(Object? id) =>
      id is String && id.isNotEmpty && id.length <= 128 ? id : null;

  /// Longest reaction accepted, in UTF-16 units: room for the longest
  /// single emoji (families and couples with skin tones, subdivision flags).
  static const int maxReactionLength = 32;

  /// Whether [emoji] can be a reaction: exactly one emoji, or `''` (none).
  static bool isValidReaction(String emoji) =>
      emoji.isEmpty ||
      (emoji.length <= maxReactionLength && isSingleEmoji(emoji));

  Future<void> _onReaction(String peerId, Map<String, dynamic> event) async {
    final id = _shortId(event['id']);
    final emoji = event['emoji'];
    if (id == null || emoji is! String || !isValidReaction(emoji)) return;
    await _messages.setReaction(
      peerId,
      id,
      mine: false,
      emoji: emoji.isEmpty ? null : emoji,
    );
  }

  /// Applies an edit only to a text message the peer wrote.
  Future<void> _onEdit(String peerId, Map<String, dynamic> event) async {
    final id = _shortId(event['id']);
    final text = event['message'];
    if (id == null || text is! String) return;
    final target = await _messages.find(peerId, id);
    if (target == null || target.outgoing) return;
    await _messages.editText(peerId, id, text);
  }

  /// Deletes, for everyone, only messages the peer wrote.
  Future<void> _onDelete(String peerId, Map<String, dynamic> event) async {
    final ids = event['ids'];
    if (ids is! List) return;
    final theirs = <String>[];
    for (final id in ids.map(_shortId).nonNulls.take(500)) {
      final target = await _messages.find(peerId, id);
      if (target != null && !target.outgoing) theirs.add(id);
    }
    if (theirs.isEmpty) return;
    await _deleteFiles(await _messages.markDeleted(peerId, theirs));
  }

  Future<void> _onReceipt(Map<String, dynamic> event) async {
    final peerId = event['from'] as String?;
    final ids = event['ids'];
    if (peerId == null || ids is! List) return;
    final status = switch (event['status']) {
      'delivered' => DeliveryStatus.delivered,
      'read' => DeliveryStatus.read,
      _ => null,
    };
    if (status == null) return;
    await _messages.applyReceipt(peerId, ids.whereType<String>(), status);
  }

  /// Sends a delivered or read receipt if the peer supports them.
  Future<void> _receipt(
    String peerId,
    List<String> ids, {
    required bool read,
  }) async {
    if (ids.isEmpty || !_transport.supportsReceipts(peerId)) return;
    try {
      await _transport.sendReceipt(peerId, read ? 'read' : 'delivered', ids);
    } catch (e) {
      log('Receipt to $peerId not sent: $e');
    }
  }

  Future<void> _onFile(Map<String, dynamic> event) async {
    final peerId = event['from'] as String?;
    if (peerId == null) return;
    final name = event['name'] as String?;
    final fileName = event['fileName'] as String?;
    // Only kinds a file can be; anything else (or unknown) is a file.
    final kind = switch (event['fileType']) {
      'image' => MessageKind.image,
      'video' => MessageKind.video,
      'audio' => MessageKind.audio,
      'sticker' => MessageKind.sticker,
      _ => MessageKind.file,
    };

    await _peers.recordSeen(peerId, displayName: name);
    final id = '${event['timestamp'] ?? newMessageId()}';
    // Sent again after it was cancelled or failed: the same message starts
    // over, so its progress and completion are shown again.
    final restarted = await _messages.restartIncoming(
      peerId,
      id,
      fileName: fileName,
      filePath: event['filePath'] as String?,
      fileSize: event['fileSize'] as int?,
    );
    if (restarted) {
      _canceled.remove(id);
      _lastProgressSave.remove(id);
    }
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: id,
        outgoing: false,
        kind: kind,
        body: Value(cleanCaption(event['caption']) ?? ''),
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.received,
        isRead: Value(_isSeen(peerId)),
        fileName: Value(fileName),
        filePath: Value(event['filePath'] as String?),
        fileSize: Value(event['fileSize'] as int?),
        transferState: const Value(TransferState.inProgress),
        transferProgress: const Value(0),
      ),
      mode: InsertMode.insertOrIgnore,
    );
    if (!hooks.isInForeground()) {
      await hooks.notifyMessage(
        peerId,
        name ?? 'New file',
        fileNotice(
          kind,
          fileName: fileName,
          caption: cleanCaption(event['caption']),
        ),
      );
    }
  }

  Future<void> _onProgress(Map<String, dynamic> event) async {
    final id = event['id'] as String?;
    if (id == null) return;
    final state = switch (event['status'] as int?) {
      TransferStatus.success => TransferState.completed,
      TransferStatus.failed => TransferState.failed,
      TransferStatus.canceled => TransferState.canceled,
      TransferStatus.paused => TransferState.paused,
      _ => TransferState.inProgress,
    };

    // Late progress from before a cancel must not revive the transfer.
    if (state == TransferState.inProgress && _canceled.contains(id)) return;
    if (state != TransferState.inProgress) _canceled.remove(id);

    final fraction = (event['progress'] as num?)?.toDouble();
    if (state == TransferState.inProgress && fraction != null) {
      final size = _sizes[id] ??= await _messages.fileSizeOf(id);
      if (size != null && size > 0) meter.update(id, fraction, size);
    } else if (state != TransferState.inProgress) {
      meter.end(id);
      _sizes.remove(id);
    }

    final now = DateTime.now();
    if (state == TransferState.inProgress) {
      final last = _lastProgressSave[id];
      if (last != null && now.difference(last) < progressSaveInterval) return;
      _lastProgressSave[id] = now;
    } else {
      _lastProgressSave.remove(id);
    }

    final rows = await _messages.updateTransfer(
      id,
      state: state,
      progress: (event['progress'] as num?)?.toDouble(),
      filePath: event['filePath'] as String?,
    );
    if (state == TransferState.completed) {
      for (final row in rows.where((r) => !r.outgoing)) {
        await _receipt(row.peerId, [row.id], read: row.isRead);
        if (row.filePath case final path?) {
          await hooks.mediaReceived(path, row.kind);
        }
      }
    }
  }

  bool _isSeen(String peerId) =>
      hooks.isInForeground() && hooks.isChatOpen(peerId);

  // ---------------------------------------------------------------------------
  // Outgoing
  // ---------------------------------------------------------------------------

  /// Makes sure [peerId] has a row, e.g. before opening a chat with a peer
  /// that was only discovered.
  Future<void> ensurePeer(String peerId, {String? displayName}) =>
      _peers.recordSeen(peerId, displayName: displayName);

  /// Stores a text message and sends it as soon as the peer is reachable.
  ///
  /// The message starts as [DeliveryStatus.queued]. If the peer is connected
  /// it is sent right away; otherwise it waits in the outbox and the
  /// transport is asked to connect. Completes when the outbox for this peer
  /// has been worked through (or the peer is unreachable).
  Future<void> sendText(String peerId, String text, {String? replyTo}) async {
    await _peers.recordSeen(peerId);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: newMessageId(),
        outgoing: true,
        kind: MessageKind.text,
        body: Value(text),
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.queued,
        isRead: const Value(true),
        replyToId: Value(replyTo),
      ),
    );
    await flush(peerId);
  }

  // ---------------------------------------------------------------------------
  // Reactions, edits, deletion for everyone, forwarding
  // ---------------------------------------------------------------------------

  /// Sets this user's reaction to a message (null removes it).
  Future<void> react(String peerId, String id, String? emoji) async {
    if (emoji != null && !isValidReaction(emoji)) {
      throw ArgumentError.value(emoji, 'emoji', 'not a single emoji');
    }
    await _messages.setReaction(peerId, id, mine: true, emoji: emoji);
    await _sendAction(peerId, {
      'type': 'reaction',
      'id': id,
      'emoji': emoji ?? '',
    });
  }

  /// Changes the text of one of this user's text messages. A message still
  /// in the outbox is just changed; the peer gets the new text with it.
  Future<void> editMessage(String peerId, String id, String text) async {
    final m = await _messages.find(peerId, id);
    if (m == null ||
        !m.outgoing ||
        m.kind != MessageKind.text ||
        m.deletedAt != null) {
      return;
    }
    await _messages.editText(peerId, id, text);
    if (m.delivery == DeliveryStatus.queued) return;
    await _sendAction(peerId, {'type': 'edit', 'id': id, 'message': text});
  }

  /// Deletes this user's messages on both devices. Messages that never left
  /// the outbox are simply deleted. Files sent from here are deleted too.
  Future<void> deleteForEveryone(String peerId, Iterable<String> ids) async {
    final sent = <String>[];
    final unsent = <String>[];
    for (final id in ids) {
      final m = await _messages.find(peerId, id);
      if (m == null || !m.outgoing || m.deletedAt != null) continue;
      (m.delivery == DeliveryStatus.queued ? unsent : sent).add(id);
    }
    if (unsent.isNotEmpty) {
      await _deleteFiles(await _messages.delete(peerId, unsent));
    }
    if (sent.isEmpty) return;
    await _deleteFiles(await _messages.markDeleted(peerId, sent));
    await _sendAction(peerId, {'type': 'delete', 'ids': sent});
  }

  /// Sends copies of messages [ids] from the chat with [fromPeerId] to each
  /// of [peerIds], in conversation order: text as text, attachments as new
  /// files. Deleted messages and attachments not fully received are
  /// skipped.
  Future<void> forward(
    String fromPeerId,
    Iterable<String> ids,
    Iterable<String> peerIds,
  ) async {
    final ordered = await _messages.findOrdered(fromPeerId, ids);
    for (final peerId in peerIds) {
      for (final m in ordered) {
        if (m.deletedAt != null) continue;
        switch (m.kind) {
          case MessageKind.text:
            await sendText(peerId, m.body);
          case MessageKind.image:
          case MessageKind.video:
          case MessageKind.audio:
          case MessageKind.file:
          case MessageKind.sticker:
            final path = m.filePath;
            if (path == null ||
                m.transferState != TransferState.completed && !m.outgoing ||
                !File(path).existsSync()) {
              continue;
            }
            await sendAttachment(
              peerId,
              sourcePath: path,
              name: m.fileName ?? p.basename(path),
              kind: m.kind,
            );
          case MessageKind.call:
          case MessageKind.system:
            break;
        }
      }
    }
  }

  /// Sends an action now if the peer is connected, otherwise keeps it until
  /// it is. Peers on protocol v1 don't understand actions; they are dropped
  /// for them (the change stays on this device).
  Future<void> _sendAction(String peerId, Map<String, dynamic> action) async {
    if (_transport.isConnected(peerId)) {
      if (!_transport.supportsReceipts(peerId)) {
        log('Not sending ${action['type']} to v1 peer $peerId');
        return;
      }
      try {
        await _transport.sendAction(peerId, action);
        return;
      } catch (e) {
        log('Action to $peerId not sent, keeping it: $e');
      }
    }
    await _messages.queueAction(peerId, jsonEncode(action));
    _transport.setWanted(peerId, wanted: true);
  }

  /// Sends the actions waiting for [peerId], oldest first.
  Future<void> _flushActions(String peerId) async {
    final pending = await _messages.pendingActions(peerId);
    if (pending.isEmpty) return;
    if (!_transport.supportsReceipts(peerId)) {
      log('Dropping ${pending.length} actions for v1 peer $peerId');
      await _messages.clearActions(peerId);
      return;
    }
    for (final a in pending) {
      if (!_transport.isConnected(peerId)) return;
      try {
        await _transport.sendAction(
          peerId,
          jsonDecode(a.payload) as Map<String, dynamic>,
        );
      } catch (e) {
        log('Action to $peerId not sent: $e');
        return;
      }
      await _messages.removeAction(a.id);
    }
  }

  /// Copies [sourcePath] into the sent-files folder, stores the message, and
  /// queues the transfer like [sendText]. Progress arrives through the
  /// transport.
  ///
  /// With [copy] false the file is sent from where it is (voice notes, which
  /// are already recorded into an app folder).
  Future<void> sendAttachment(
    String peerId, {
    required String sourcePath,
    required String name,
    required MessageKind kind,
    bool copy = true,
    String? caption,
  }) async {
    final path = copy ? await _copyToSent(sourcePath, name, kind) : sourcePath;
    final fileName = p.basename(path);

    await _peers.recordSeen(peerId);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: newMessageId(),
        outgoing: true,
        kind: kind,
        body: Value(cleanCaption(caption) ?? ''),
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.queued,
        isRead: const Value(true),
        fileName: Value(fileName),
        filePath: Value(path),
        mimeType: Value(_mimeType(kind, fileName)),
        fileSize: Value(await File(path).length()),
      ),
    );
    await flush(peerId);
  }

  /// Puts a failed message back in the outbox and tries again.
  /// Cancels a file transfer in either direction, running or waiting.
  ///
  /// An outgoing file is marked failed so the outbox leaves it alone; retry
  /// sends it again from the start. An incoming file loses what was
  /// received; the sender has to send it again.
  Future<void> cancelTransfer(String peerId, String id) async {
    final row = await _messages.find(peerId, id);
    if (row == null || row.transferState == TransferState.completed) return;
    meter.end(id);
    _sizes.remove(id);
    _canceled.add(id);
    await _messages.markCanceled(peerId, id);
    try {
      await _transport.cancelFile(peerId, id);
    } catch (e) {
      log('Cancelling $id with $peerId failed: $e');
    }
  }

  Future<void> retry(String peerId, String id) async {
    _canceled.remove(id);
    await _messages.requeue(peerId, id);
    await flush(peerId);
  }

  Future<void> _onPeerConnected(String peerId) async {
    try {
      if (_transport.supportsReceipts(peerId)) {
        await _messages.requeueUnacked(peerId);
      }
      await flush(peerId);
      // After the messages, so edits and deletions find their targets.
      await _flushActions(peerId);
    } catch (e, st) {
      log('Flushing outbox for $peerId failed', error: e, stackTrace: st);
    }
  }

  /// Sends everything queued for [peerId], oldest first, if it is connected.
  /// Only one flush runs per peer; a request during a flush runs another one
  /// afterwards.
  Future<void> flush(String peerId) {
    final running = _flushes[peerId];
    if (running != null) {
      _flushAgain.add(peerId);
      return running;
    }
    final future = _doFlush(peerId).whenComplete(() {
      _flushes.remove(peerId);
      if (_flushAgain.remove(peerId)) unawaited(flush(peerId));
    });
    _flushes[peerId] = future;
    return future;
  }

  Future<void> _doFlush(String peerId) async {
    for (final message in await _messages.outbox(peerId)) {
      if (!_transport.isConnected(peerId)) break;
      if (!await _sendOne(message)) break;
    }
    final waiting =
        (await _messages.outbox(peerId)).isNotEmpty ||
        (await _messages.pendingActions(peerId)).isNotEmpty;
    _transport.setWanted(peerId, wanted: waiting);
  }

  /// Sends one queued message. Returns false if the connection seems gone,
  /// which stops the flush until the peer reconnects.
  Future<bool> _sendOne(MessageRow m) async {
    if (m.kind == MessageKind.text) {
      await _messages.setDeliveryIf(
        m.peerId,
        m.id,
        DeliveryStatus.sending,
        from: const [DeliveryStatus.queued],
      );
      try {
        await _transport.sendText(m.id, m.peerId, m.body, replyTo: m.replyToId);
      } catch (e) {
        log('Send to ${m.peerId} failed, keeping it queued: $e');
        await _messages.setDeliveryIf(
          m.peerId,
          m.id,
          DeliveryStatus.queued,
          from: const [DeliveryStatus.sending],
        );
        return false;
      }
      await _messages.setDeliveryIf(
        m.peerId,
        m.id,
        DeliveryStatus.sent,
        from: const [DeliveryStatus.sending],
      );
      return true;
    }

    final path = m.filePath;
    if (path == null) {
      await _messages.setDelivery(m.peerId, m.id, DeliveryStatus.failed);
      return true;
    }
    await _messages.startTransfer(m.peerId, m.id);
    try {
      await _transport.sendFile(
        m.id,
        m.peerId,
        path,
        m.fileName ?? 'file',
        fileType: m.kind == MessageKind.sticker
            ? MessageKind.sticker.name
            : null,
        caption: m.body.isEmpty ? null : m.body,
      );
    } on TransferInterrupted catch (e) {
      // The connection dropped: keep it queued. v2 continues where it
      // stopped when the peer reconnects.
      log('File to ${m.peerId} paused: $e');
      await _messages.updateTransfer(m.id, state: TransferState.paused);
      await _messages.setDeliveryIf(
        m.peerId,
        m.id,
        DeliveryStatus.queued,
        from: const [DeliveryStatus.sending],
      );
      return false;
    } on TransferCanceled {
      // Cancelled by either side: kept as cancelled, not retried, until the
      // user taps retry.
      await _messages.markCanceled(m.peerId, m.id);
      return _transport.isConnected(m.peerId);
    } catch (e) {
      // Refused, unreadable file, or a v1 transfer that broke: the user can
      // retry it.
      log('File to ${m.peerId} failed: $e');
      await _messages.updateTransfer(m.id, state: TransferState.failed);
      await _messages.setDelivery(m.peerId, m.id, DeliveryStatus.failed);
      return _transport.isConnected(m.peerId);
    }
    await _messages.setDeliveryIf(
      m.peerId,
      m.id,
      DeliveryStatus.sent,
      from: const [DeliveryStatus.sending],
    );
    return true;
  }

  Future<String> _copyToSent(
    String sourcePath,
    String name,
    MessageKind kind,
  ) async {
    final dir = p.join(
      await _filesDir(),
      MediaFolder.of(kind.name, fileName: name).path(sent: true),
    );
    await Directory(dir).create(recursive: true);
    final target = await uniqueFilePath(dir, name);
    await File(sourcePath).copy(target);
    return target;
  }

  static String? _mimeType(MessageKind kind, String fileName) {
    final ext = p.extension(fileName).replaceFirst('.', '').toLowerCase();
    if (ext.isEmpty) return null;
    final group = switch (kind) {
      MessageKind.image => 'image',
      MessageKind.video => 'video',
      MessageKind.audio => 'audio',
      _ => 'application',
    };
    return '$group/$ext';
  }

  /// Adds a call-log entry. [duration] is `mm:ss`, or null if the call was
  /// not answered; [video] marks a video call.
  Future<void> recordCall(
    String peerId, {
    required String id,
    required bool outgoing,
    String? duration,
    String? peerName,
    bool video = false,
  }) async {
    await _peers.recordSeen(peerId, displayName: peerName);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: id,
        outgoing: outgoing,
        kind: MessageKind.call,
        body: Value(outgoing ? 'Outgoing' : 'Incoming'),
        createdAt: DateTime.now(),
        delivery: outgoing ? DeliveryStatus.sent : DeliveryStatus.received,
        isRead: const Value(true),
        callDuration: Value(duration),
        callVideo: Value(video),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Read state and deletion
  // ---------------------------------------------------------------------------

  /// Marks the conversation read and tells the peer (read receipts).
  Future<void> markRead(String peerId) async {
    final ids = await _messages.markConversationRead(peerId);
    await _receipt(peerId, ids, read: true);
  }

  /// Deletes messages; with [deleteMedia] also their files.
  Future<void> deleteMessages(
    String peerId,
    Iterable<String> ids, {
    bool deleteMedia = false,
  }) async {
    final removed = await _messages.delete(peerId, ids);
    if (deleteMedia) await _deleteFiles(removed);
  }

  Future<void> clearConversation(
    String peerId, {
    bool deleteMedia = false,
  }) async {
    final removed = await _messages.clearConversation(peerId);
    if (deleteMedia) await _deleteFiles(removed);
  }

  /// The most chats that can be pinned, as in WhatsApp.
  static const maxPinned = 3;

  /// Pins [peerIds] to the top of the chat list, or unpins them. Pinning
  /// that would make more than [maxPinned] pins nothing and returns false.
  Future<bool> setPinned(
    Iterable<String> peerIds, {
    required bool pinned,
  }) async {
    final ids = peerIds.toSet();
    if (pinned) {
      final already = await _peers.pinnedIds();
      if (already.union(ids).length > maxPinned) return false;
      // Already pinned ones keep their place.
      ids.removeAll(already);
    }
    await _peers.setPinned(ids, pinned: pinned);
    return true;
  }

  /// Deletes the conversation and the contact; with [deleteMedia] also the
  /// files. The peer reappears if it connects again.
  Future<void> deleteChat(String peerId, {bool deleteMedia = false}) async {
    await clearConversation(peerId, deleteMedia: deleteMedia);
    await _peers.delete(peerId);
  }

  static Future<void> _deleteFiles(List<MessageRow> rows) async {
    for (final row in rows) {
      final path = row.filePath;
      if (path == null || path.isEmpty) continue;
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (e) {
        log('Failed to delete $path: $e');
      }
    }
  }
}
