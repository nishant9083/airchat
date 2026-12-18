import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/shared/format/time_format.dart';

/// One item of the message list: a single message, or an album of photos
/// and videos sent together, shown as one grid.
///
/// Albums are found when the list is drawn, not stored, like WhatsApp
/// does: consecutive photos and videos from the same side, not replies,
/// each at most [albumGap] after the one before, on the same day. Works
/// for messages from any version, including 1.x devices.
sealed class ChatEntry {
  const ChatEntry();

  /// The newest message of the entry (the one the list keys it by).
  MessageRow get newest;

  /// The oldest message (its day decides the day separator).
  MessageRow get oldest;

  /// Whether the message with [id] is part of this entry.
  bool contains(String id);
}

class SingleEntry extends ChatEntry {
  const SingleEntry(this.msg);

  final MessageRow msg;

  @override
  MessageRow get newest => msg;

  @override
  MessageRow get oldest => msg;

  @override
  bool contains(String id) => msg.id == id;
}

class AlbumEntry extends ChatEntry {
  AlbumEntry(this.items)
    : assert(items.length >= minAlbumSize && items.length <= maxAlbumSize);

  /// Oldest first, the order they are shown in.
  final List<MessageRow> items;

  bool get outgoing => items.first.outgoing;

  @override
  MessageRow get newest => items.last;

  @override
  MessageRow get oldest => items.first;

  @override
  bool contains(String id) => items.any((m) => m.id == id);
}

/// The most time between two photos for them to share an album. Photos
/// picked together are sent within a second or two; on the receiving side
/// each arrives once the one before it is done, so allow for transfers.
const albumGap = Duration(minutes: 2);

const minAlbumSize = 2;

/// Longer runs are split into several albums, like Telegram's 10.
const maxAlbumSize = 10;

/// Whether [msg] can be part of an album.
bool albumable(MessageRow msg) =>
    (msg.kind == MessageKind.image || msg.kind == MessageKind.video) &&
    msg.deletedAt == null &&
    msg.replyToId == null &&
    // Like WhatsApp, a photo with a caption stands on its own.
    msg.body.isEmpty;

/// Groups [newestFirst] (the order the list shows them, bottom up) into
/// entries, also newest first.
List<ChatEntry> groupIntoEntries(List<MessageRow> newestFirst) {
  final entries = <ChatEntry>[];
  // The current run, oldest first.
  var run = <MessageRow>[];

  // [entries] is built oldest first and reversed at the end.
  void flush() {
    // Split into albums of at most maxAlbumSize from the oldest, so full
    // albums come first; a rest of one is a single message.
    for (var i = 0; i < run.length; i += maxAlbumSize) {
      final end = i + maxAlbumSize > run.length ? run.length : i + maxAlbumSize;
      final chunk = run.sublist(i, end);
      if (chunk.length >= minAlbumSize) {
        entries.add(AlbumEntry(chunk));
      } else {
        entries.addAll([for (final m in chunk) SingleEntry(m)]);
      }
    }
    run = [];
  }

  bool joins(MessageRow older, MessageRow newer) =>
      older.outgoing == newer.outgoing &&
      isSameDay(older.createdAt, newer.createdAt) &&
      newer.createdAt.difference(older.createdAt).abs() <= albumGap;

  // Walk oldest to newest, so runs build in the order they're shown.
  for (final msg in newestFirst.reversed) {
    if (!albumable(msg)) {
      flush();
      entries.add(SingleEntry(msg));
      continue;
    }
    if (run.isNotEmpty && !joins(run.last, msg)) flush();
    run.add(msg);
  }
  flush();
  return entries.reversed.toList();
}

/// How many tiles go in each row of an album of [count], top to bottom.
List<int> albumRows(int count) => switch (count) {
  2 => [2],
  3 => [1, 2],
  4 => [2, 2],
  5 => [2, 3],
  6 => [3, 3],
  7 => [1, 3, 3],
  8 => [2, 3, 3],
  9 => [3, 3, 3],
  10 => [1, 3, 3, 3],
  _ => throw ArgumentError.value(count, 'count', 'albums hold 2 to 10'),
};
