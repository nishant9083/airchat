import 'dart:async';

import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/models/chat_message.dart';
import 'package:airchat/data/models/chat_user.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/transfer_progress.dart';

/// Saves file-transfer progress onto the matching [ChatMessage].
///
/// One app-wide listener replaces the v1.0 listeners in each chat screen.
/// Those were never cancelled, saved the whole conversation for every 64 KiB
/// chunk, and lost the final status if the chat was closed mid-transfer.
///
/// In-progress updates are saved at most once per [saveInterval] per message;
/// success and failure are always saved immediately.
class TransferTracker {
  TransferTracker._();
  static final TransferTracker instance = TransferTracker._();

  static const Duration saveInterval = Duration(milliseconds: 500);

  StreamSubscription<Map<String, dynamic>>? _sub;
  final Map<String, DateTime> _lastSaved = {};

  /// Message id -> owning user id, so the conversation is searched only once.
  final Map<String, String> _owner = {};

  void start() {
    _sub ??= ConnectionService.fileTransferProgressStream.listen(_onEvent);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  Future<void> _onEvent(Map<String, dynamic> event) async {
    final id = event['id'] as String?;
    if (id == null) return;
    final status = event['status'] as int?;
    final progress = (event['progress'] as num?)?.toDouble();

    final isFinal = status != TransferStatus.inProgress;
    final now = DateTime.now();
    final last = _lastSaved[id];
    if (!isFinal && last != null && now.difference(last) < saveInterval) return;

    final found = _find(id);
    if (found == null) return;
    final (user, msg) = found;
    msg
      ..status = status
      ..transferProgress = progress;
    await user.save();

    if (isFinal) {
      _lastSaved.remove(id);
      _owner.remove(id);
    } else {
      _lastSaved[id] = now;
    }
  }

  (ChatUser, ChatMessage)? _find(String messageId) {
    final box = HiveBoxes.chatUsersBox;
    final cachedOwner = _owner[messageId];
    final users = cachedOwner != null ? [?box.get(cachedOwner)] : box.values;
    for (final user in users) {
      // Newest messages are at the end; transfers are almost always recent.
      for (final msg in user.messages.reversed) {
        if (msg.id == messageId) {
          _owner[messageId] = user.id;
          return (user, msg);
        }
      }
    }
    return null;
  }
}
