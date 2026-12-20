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
  AlbumEntry(this.items) : assert(items.length >= minAlbumSize);

  /// Oldest first, the order they are shown in.
  final List<MessageRow> items;

  /// How many items the grid has no room for. The grid shows at most
  /// [albumGridMax] tiles; when there are more, the last one is covered
  /// by "+N" (so it counts as hidden too) and opens the whole album.
  int get hiddenCount =>
      items.length > albumGridMax ? items.length - (albumGridMax - 1) : 0;

  /// The items under the "+N" tile, oldest first; empty when all fit.
  List<MessageRow> get hidden =>
      hiddenCount == 0 ? const [] : items.sublist(albumGridMax - 1);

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

/// The most tiles an album's grid shows, like WhatsApp: a 2x2 grid whose
/// last tile says "+N" when there are more. There is no limit on how many
/// an album holds.
const albumGridMax = 4;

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
    if (run.length >= minAlbumSize) {
      entries.add(AlbumEntry(run));
    } else {
      entries.addAll([for (final m in run) SingleEntry(m)]);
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

/// How many tiles go in each row of the grid of an album of [count], top
/// to bottom. From four on it is always 2x2 (see [albumGridMax]).
List<int> albumRows(int count) => switch (count) {
  2 => [2],
  3 => [1, 2],
  >= albumGridMax => [2, 2],
  _ => throw ArgumentError.value(count, 'count', 'albums hold 2 or more'),
};
