/// Grouping of message notifications, one per chat, like WhatsApp.
///
/// Every incoming message adds a line to its chat's [ChatThread] and the
/// chat's single notification is shown again with all of its lines, instead
/// of a new notification per message. Photos and videos without a caption
/// that arrive one after another (an album) share one line ("📷 4 photos").
///
/// Plain Dart, so it can be tested without the notification plugin;
/// `NotificationUtil` turns threads into platform notifications.
library;

/// What an incoming message is, for its line in the notification.
enum NoticeKind { text, photo, gif, video, voice, audio, sticker, file }

/// One incoming message, as the notification shows it.
class Notice {
  const Notice(this.kind, [this.text]);
  const Notice.text(String this.text) : kind = NoticeKind.text;

  final NoticeKind kind;

  /// The message text, a caption or a file name; null for media without a
  /// caption.
  final String? text;

  /// Whether it can join an album line: a photo or video, no caption.
  bool get isAlbumItem =>
      (kind == NoticeKind.photo || kind == NoticeKind.video) &&
      (text == null || text!.isEmpty);

  /// The line shown for this message alone.
  String get line {
    final t = text;
    final has = t != null && t.isNotEmpty;
    return switch (kind) {
      NoticeKind.text => t ?? '',
      NoticeKind.photo => has ? '📷 $t' : '📷 Photo',
      NoticeKind.gif => has ? '👾 $t' : '👾 GIF',
      NoticeKind.video => has ? '🎥 $t' : '🎥 Video',
      NoticeKind.voice => '🎤 Voice message',
      NoticeKind.audio => has ? '🎵 $t' : '🎵 Audio',
      NoticeKind.sticker => '💟 Sticker',
      NoticeKind.file => has ? '📄 $t' : '📄 File',
    };
  }
}

/// One line of a chat's notification.
class ThreadLine {
  ThreadLine._(this._notice, this.time)
    : _photos = _notice.kind == NoticeKind.photo ? 1 : 0,
      _videos = _notice.kind == NoticeKind.video ? 1 : 0;

  final Notice _notice;
  int _photos;
  int _videos;

  /// When the newest message of the line arrived.
  DateTime time;

  bool get _isAlbum => _notice.isAlbumItem;

  String get text {
    if (!_isAlbum || _photos + _videos == 1) return _notice.line;
    String n(int count, String one) => count == 1 ? '1 $one' : '$count ${one}s';
    if (_videos == 0) return '📷 ${n(_photos, 'photo')}';
    if (_photos == 0) return '🎥 ${n(_videos, 'video')}';
    return '📷 ${n(_photos, 'photo')} and ${n(_videos, 'video')}';
  }
}

/// The unread messages of one chat since AirChat was last opened.
class ChatThread {
  ChatThread._(this.peerId, this.name);

  final String peerId;

  /// The sender's name as of the newest message.
  String name;

  /// How many messages the notification stands for (lines can hold more
  /// than one, and the oldest lines are dropped).
  int count = 0;

  final List<ThreadLine> _lines = [];
  DateTime? _alertedAt;

  /// Oldest first; at most [MessageThreads.maxLines].
  List<ThreadLine> get lines => List.unmodifiable(_lines);

  DateTime get updatedAt => _lines.last.time;

  /// The notification's id: the same for every update of this chat, so it
  /// replaces the one shown before.
  int get notificationId => MessageThreads.idFor(peerId);

  /// Title where the platform shows only a title and a body (desktop):
  /// the name, and how many messages once there is more than one.
  String get title => count > 1 ? '$name · $count messages' : name;

  /// Body where the platform shows only a title and a body: the newest
  /// [MessageThreads.desktopLines] lines.
  String get body {
    final from = _lines.length - MessageThreads.desktopLines;
    return _lines.skip(from < 0 ? 0 : from).map((l) => l.text).join('\n');
  }
}

/// The chats with notifications showing, newest first.
class MessageThreads {
  /// Lines kept per chat (Android shows about this many).
  static const int maxLines = 8;

  /// Lines in a desktop notification's body.
  static const int desktopLines = 3;

  /// After a notification sounds, updates to the same chat within this long
  /// are silent, so an album or a burst of messages sounds once.
  static const Duration quietFor = Duration(seconds: 3);

  /// Id of the Android summary ("5 messages from 2 chats"). Chat ids are
  /// kept clear of it.
  static const int summaryId = 1;

  final Map<String, ChatThread> _threads = {};

  bool get isEmpty => _threads.isEmpty;

  /// Newest first.
  List<ChatThread> get chats =>
      _threads.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  /// Messages across all chats.
  int get messageCount => _threads.values.fold(0, (n, t) => n + t.count);

  /// Text of the summary that stands for all chats.
  String get summary {
    final m = messageCount;
    final c = _threads.length;
    return '$m ${m == 1 ? 'message' : 'messages'} from '
        '$c ${c == 1 ? 'chat' : 'chats'}';
  }

  /// Adds [notice] from [peerId] at [now]. Returns its chat and whether
  /// the update should sound (see [quietFor]).
  ({ChatThread thread, bool alert}) add(
    String peerId,
    String name,
    Notice notice,
    DateTime now,
  ) {
    final thread = _threads.putIfAbsent(
      peerId,
      () => ChatThread._(peerId, name),
    )..name = name;
    thread.count++;
    final last = thread._lines.isEmpty ? null : thread._lines.last;
    if (last != null && last._isAlbum && notice.isAlbumItem) {
      if (notice.kind == NoticeKind.photo) {
        last._photos++;
      } else {
        last._videos++;
      }
      last.time = now;
    } else {
      thread._lines.add(ThreadLine._(notice, now));
      if (thread._lines.length > maxLines) thread._lines.removeAt(0);
    }
    final alertedAt = thread._alertedAt;
    final alert = alertedAt == null || now.difference(alertedAt) >= quietFor;
    if (alert) thread._alertedAt = now;
    return (thread: thread, alert: alert);
  }

  /// Forgets [peerId]'s chat (its notification was cleared).
  ChatThread? remove(String peerId) => _threads.remove(peerId);

  /// Forgets every chat (all notifications were cleared).
  void clear() => _threads.clear();

  /// A notification id for [peerId]'s chat that stays the same across
  /// restarts (FNV-1a, so not [String.hashCode]), positive and never
  /// [summaryId] or the low ids used for other notifications.
  static int idFor(String peerId) {
    var h = 0x811c9dc5;
    for (final unit in peerId.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    h &= 0x7FFFFFFF;
    return h < 1000 ? h + 1000 : h;
  }
}
