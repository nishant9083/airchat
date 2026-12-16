import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/legacy/chat_message.dart';
import 'package:airchat/data/legacy/chat_user.dart';
import 'package:drift/drift.dart';

/// Copies v1 chat history (Hive `chat_users` box) into the Drift database.
///
/// Runs once, in a single transaction: either everything is imported or
/// nothing is. Rows that already exist are skipped, so running it again is
/// harmless. The Hive files are left on disk as a backup.
/// See docs/data/storage.md for the field mapping.
class HiveImporter {
  HiveImporter(this._db);

  final AppDatabase _db;

  /// Imports [users] and returns how many messages were written.
  Future<int> import(Iterable<ChatUser> users) {
    return _db.transaction(() async {
      var count = 0;
      for (final user in users) {
        await _db
            .into(_db.peers)
            .insert(
              PeersCompanion.insert(
                id: user.id,
                displayName: user.name,
                lastSeenAt: user.lastSeen,
              ),
              mode: InsertMode.insertOrIgnore,
            );
        await _db.batch((b) {
          b.insertAll(_db.messages, [
            for (final m in user.messages) messageFromLegacy(user.id, m),
          ], mode: InsertMode.insertOrIgnore);
        });
        count += user.messages.length;
      }
      return count;
    });
  }

  /// Maps one v1 message to a row. Public for tests.
  static MessagesCompanion messageFromLegacy(String peerId, ChatMessage m) {
    // Only the types v1 wrote; anything else (including kinds added since,
    // like stickers) is a file.
    final kind = switch (m.type) {
      'text' => MessageKind.text,
      'image' => MessageKind.image,
      'video' => MessageKind.video,
      'audio' => MessageKind.audio,
      'call' => MessageKind.call,
      _ => MessageKind.file,
    };
    final hasAttachment = switch (kind) {
      MessageKind.image ||
      MessageKind.video ||
      MessageKind.audio ||
      MessageKind.file ||
      MessageKind.sticker => true,
      MessageKind.text || MessageKind.call || MessageKind.system => false,
    };
    final transfer = hasAttachment ? _transferFromStatus(m.status) : null;

    final DeliveryStatus delivery;
    if (!m.isMe) {
      delivery = DeliveryStatus.received;
    } else if (m.status == 2) {
      delivery = DeliveryStatus.failed;
    } else {
      delivery = DeliveryStatus.sent;
    }

    return MessagesCompanion.insert(
      peerId: peerId,
      id: m.id,
      outgoing: m.isMe,
      kind: kind,
      body: Value(m.text),
      createdAt: m.timestamp,
      delivery: delivery,
      isRead: Value(m.isMe || m.isRead),
      fileName: Value(m.fileName),
      filePath: Value(m.filePath),
      mimeType: Value(m.mimeType),
      transferState: Value(transfer),
      transferProgress: Value(transfer == TransferState.completed ? 1.0 : null),
      callDuration: Value(m.duration),
    );
  }

  /// v1 status codes: 1 success, 2 failed, 3 in progress, 4 cancelled.
  /// A transfer still "in progress" in old data was cut off, so it failed.
  /// Messages without a status predate tracking and finished.
  static TransferState _transferFromStatus(int? status) => switch (status) {
    2 || 3 => TransferState.failed,
    4 => TransferState.canceled,
    _ => TransferState.completed,
  };
}
