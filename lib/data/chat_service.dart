import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// What [ChatService] needs from the network. [ConnectionServiceTransport]
/// is the real one; tests use a fake.
abstract interface class ChatTransport {
  /// Decrypted chat messages: `from`, `name`, `message`, `type`, `timestamp`.
  Stream<Map<String, dynamic>> get messageEvents;

  /// Incoming file headers: `from`, `name`, `fileName`, `filePath`,
  /// `fileType`, `timestamp`.
  Stream<Map<String, dynamic>> get fileEvents;

  /// Transfer progress: `id`, `progress`, `status` ([TransferStatus]).
  Stream<Map<String, dynamic>> get transferProgress;

  Future<void> sendText(String id, String peerId, String text);

  Future<void> sendFile(
    String id,
    String peerId,
    String filePath,
    String fileName,
  );
}

/// UI state the service consults, and how it notifies the user. Kept as
/// callbacks so the data layer does not depend on widgets.
class ChatHooks {
  const ChatHooks({
    this.isChatOpen = _never,
    this.isInForeground = _always,
    this.notifyMessage = _noNotify,
    this.notifyIncomingCall = _noCall,
  });

  /// Whether the conversation with this peer is on screen.
  final bool Function(String peerId) isChatOpen;
  final bool Function() isInForeground;
  final Future<void> Function(String title, String body) notifyMessage;
  final Future<void> Function(String callerName) notifyIncomingCall;

  static bool _never(String _) => false;
  static bool _always() => true;
  static Future<void> _noNotify(String _, String _) async {}
  static Future<void> _noCall(String _) async {}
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
    required Future<String> Function() sentFilesDir,
    this.hooks = const ChatHooks(),
  }) : _peers = peers,
       _messages = messages,
       _transport = transport,
       _sentFilesDir = sentFilesDir;

  final PeerRepository _peers;
  final MessageRepository _messages;
  final ChatTransport _transport;
  final Future<String> Function() _sentFilesDir;
  ChatHooks hooks;

  /// In-progress updates are saved at most this often per transfer; final
  /// states are always saved.
  static const Duration progressSaveInterval = Duration(milliseconds: 500);

  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];
  final Map<String, DateTime> _lastProgressSave = {};
  Future<void> _tail = Future.value();

  /// New message ids are UUIDv7: unique and ordered by creation time.
  static String newMessageId() => const Uuid().v7();

  void start() {
    if (_subs.isNotEmpty) return;
    _subs
      ..add(_transport.messageEvents.listen(_enqueue(_onMessage)))
      ..add(_transport.fileEvents.listen(_enqueue(_onFile)))
      ..add(_transport.transferProgress.listen(_enqueue(_onProgress)));
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _tail;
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

    if (event['type'] == 'call') {
      // Signalling only; ConnectionService turns it into call events and the
      // call log is written when the call ends.
      if (text == '__CALL_INVITE__' && !hooks.isInForeground()) {
        await hooks.notifyIncomingCall(name ?? 'Unknown');
      }
      return;
    }

    await _peers.recordSeen(peerId, displayName: name);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: '${event['timestamp'] ?? newMessageId()}',
        outgoing: false,
        kind: MessageKind.text,
        body: Value(text),
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.received,
        isRead: Value(_isSeen(peerId)),
      ),
      mode: InsertMode.insertOrIgnore,
    );
    if (!hooks.isInForeground()) {
      await hooks.notifyMessage(name ?? 'New message', text);
    }
  }

  Future<void> _onFile(Map<String, dynamic> event) async {
    final peerId = event['from'] as String?;
    if (peerId == null) return;
    final name = event['name'] as String?;
    final fileName = event['fileName'] as String?;
    final kind =
        MessageKind.values.asNameMap()[event['fileType']] ?? MessageKind.file;

    await _peers.recordSeen(peerId, displayName: name);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: '${event['timestamp'] ?? newMessageId()}',
        outgoing: false,
        kind: kind == MessageKind.text || kind == MessageKind.call
            ? MessageKind.file
            : kind,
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
      await hooks.notifyMessage(name ?? 'New file', fileName ?? 'File');
    }
  }

  Future<void> _onProgress(Map<String, dynamic> event) async {
    final id = event['id'] as String?;
    if (id == null) return;
    final state = switch (event['status'] as int?) {
      TransferStatus.success => TransferState.completed,
      TransferStatus.failed => TransferState.failed,
      TransferStatus.canceled => TransferState.canceled,
      _ => TransferState.inProgress,
    };

    final now = DateTime.now();
    if (state == TransferState.inProgress) {
      final last = _lastProgressSave[id];
      if (last != null && now.difference(last) < progressSaveInterval) return;
      _lastProgressSave[id] = now;
    } else {
      _lastProgressSave.remove(id);
    }

    await _messages.updateTransfer(
      id,
      state: state,
      progress: (event['progress'] as num?)?.toDouble(),
    );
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

  /// Stores and sends a text message. On failure the message stays, marked
  /// failed, and the error is rethrown.
  Future<void> sendText(String peerId, String text) async {
    final id = newMessageId();
    await _peers.recordSeen(peerId);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: id,
        outgoing: true,
        kind: MessageKind.text,
        body: Value(text),
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.sending,
        isRead: const Value(true),
      ),
    );
    try {
      await _transport.sendText(id, peerId, text);
      await _messages.setDelivery(peerId, id, DeliveryStatus.sent);
    } catch (_) {
      await _messages.setDelivery(peerId, id, DeliveryStatus.failed);
      rethrow;
    }
  }

  /// Copies [sourcePath] into the sent-files folder, stores the message, and
  /// starts the transfer. Progress arrives through the transport.
  ///
  /// With [copy] false the file is sent from where it is (voice notes, which
  /// are already recorded into an app folder).
  Future<void> sendAttachment(
    String peerId, {
    required String sourcePath,
    required String name,
    required MessageKind kind,
    bool copy = true,
  }) async {
    final id = newMessageId();
    final path = copy ? await _copyToSent(sourcePath, name) : sourcePath;
    final fileName = p.basename(path);

    await _peers.recordSeen(peerId);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: id,
        outgoing: true,
        kind: kind,
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.sending,
        isRead: const Value(true),
        fileName: Value(fileName),
        filePath: Value(path),
        mimeType: Value(_mimeType(kind, fileName)),
        fileSize: Value(await File(path).length()),
        transferState: const Value(TransferState.inProgress),
        transferProgress: const Value(0),
      ),
    );
    try {
      await _transport.sendFile(id, peerId, path, fileName);
      await _messages.setDelivery(peerId, id, DeliveryStatus.sent);
    } catch (_) {
      await _messages.updateTransfer(id, state: TransferState.failed);
      await _messages.setDelivery(peerId, id, DeliveryStatus.failed);
      rethrow;
    }
  }

  Future<String> _copyToSent(String sourcePath, String name) async {
    final dir = await _sentFilesDir();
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
  /// not answered.
  Future<void> recordCall(
    String peerId, {
    required String id,
    required bool outgoing,
    String? duration,
    String? peerName,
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
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Read state and deletion
  // ---------------------------------------------------------------------------

  Future<void> markRead(String peerId) =>
      _messages.markConversationRead(peerId);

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
