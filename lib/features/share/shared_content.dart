import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:path/path.dart' as p;

/// What another app shared to AirChat ("Share → AirChat"): files, text (a
/// link is text), or both.
class SharedContent {
  const SharedContent({this.files = const [], this.text, this.ownedDir});

  /// Paths of the shared files, in the order they were shared.
  final List<String> files;

  /// Shared text or link; null if none.
  final String? text;

  /// A folder AirChat copied the files into (Android always, Windows for
  /// items that weren't files on disk). Deleted by [discard] once they are
  /// sent or the share is cancelled; the user's own files are never
  /// deleted.
  final String? ownedDir;

  /// At most this many files and characters are taken from one share.
  static const maxFiles = 100;
  static const maxText = 65536;

  bool get isEmpty => files.isEmpty && (text?.trim().isEmpty ?? true);

  /// Photos and videos: sent with captions, like the gallery.
  List<String> get media => [
    for (final f in files)
      if (_isMedia(f)) f,
  ];

  /// Everything else, sent as files.
  List<String> get documents => [
    for (final f in files)
      if (!_isMedia(f)) f,
  ];

  static bool _isMedia(String path) => switch (fileKindFromPath(path)) {
    FileKind.image || FileKind.video => true,
    _ => false,
  };

  /// "2 photos and 1 video", "3 files", "A link", "Text".
  String get summary {
    var photos = 0;
    var videos = 0;
    var others = 0;
    for (final f in files) {
      switch (fileKindFromPath(f)) {
        case FileKind.image:
          photos++;
        case FileKind.video:
          videos++;
        case FileKind.audio || FileKind.file:
          others++;
      }
    }
    String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    final parts = [
      if (photos > 0) count(photos, 'photo'),
      if (videos > 0) count(videos, 'video'),
      if (others > 0) count(others, 'file'),
    ];
    if (parts.isEmpty) return isLink ? 'A link' : 'Text';
    if (parts.length == 1) return parts.single;
    return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
  }

  /// The text is a single web address.
  bool get isLink {
    final t = text?.trim() ?? '';
    return !t.contains(RegExp(r'\s')) &&
        (t.startsWith('http://') || t.startsWith('https://'));
  }

  /// Reads what the platform side handed over: `{files, text, dir}`.
  /// Missing files are dropped, and [ownedDir] is only kept when it is a
  /// folder AirChat itself made for shares ([isOwnedShareDir]), so a
  /// malformed hand-over can never make AirChat delete other folders.
  /// Null when nothing usable was shared.
  static SharedContent? fromMap(
    Object? raw, {
    required bool Function(String) isOwnedShareDir,
  }) {
    if (raw is! Map) return null;
    final files = <String>[];
    final list = raw['files'];
    if (list is List) {
      for (final f in list.take(maxFiles)) {
        if (f is String && f.isNotEmpty && File(f).existsSync()) files.add(f);
      }
    }
    final rawText = raw['text'];
    var text = rawText is String ? rawText.trim() : null;
    if (text != null && text.isEmpty) text = null;
    if (text != null && text.length > maxText) {
      text = text.substring(0, maxText);
    }
    final dir = raw['dir'];
    final owned = dir is String && isOwnedShareDir(dir) ? dir : null;
    final content = SharedContent(files: files, text: text, ownedDir: owned);
    if (content.isEmpty) {
      unawaitedDiscard(owned);
      return null;
    }
    return content;
  }

  /// Deletes the copies AirChat made for this share, if any.
  Future<void> discard() async {
    final dir = ownedDir;
    if (dir == null) return;
    try {
      final folder = Directory(dir);
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (e) {
      log('Removing shared copies failed: $e');
    }
  }

  static void unawaitedDiscard(String? dir) {
    if (dir != null) SharedContent(ownedDir: dir).discard().ignore();
  }

  @override
  String toString() =>
      'SharedContent(${files.length} files, text: ${text != null}, '
      'owned: ${ownedDir != null ? p.basename(ownedDir!) : null})';
}
