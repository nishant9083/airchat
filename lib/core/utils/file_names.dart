import 'dart:io';

import 'package:path/path.dart' as p;

/// Helpers for handling file names, including names that come from peers.
///
/// A name received over the network is untrusted input: always pass it
/// through [sanitizeFileName] before using it in a path.
/// See `docs/security/threat-model.md`.

const int _maxFileNameLength = 120;

/// Characters that are illegal in a file name on at least one supported OS.
final RegExp _illegalChars = RegExp(r'[<>:"/\\|?*\x00-\x1F\x7F]');

/// Names Windows reserves for devices; `CON.txt` cannot be created there.
final RegExp _windowsReserved = RegExp(
  r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\..*)?$',
  caseSensitive: false,
);

/// Turns an untrusted name into a safe, single path segment.
///
/// - Drops any directory part (`../../x` and `C:\x` become `x`).
/// - Replaces characters that are illegal on Windows, macOS or Linux.
/// - Strips leading dots and trailing dots or spaces, so the result can't be
///   hidden, `.` or `..`.
/// - Avoids Windows reserved device names.
/// - Caps the length while keeping the extension.
///
/// Falls back to [fallback] when nothing usable remains.
String sanitizeFileName(String? name, {String fallback = 'file'}) {
  if (name == null) return fallback;
  // Take the last segment for both separators, whatever the host OS.
  var base = name.split(RegExp(r'[/\\]')).last;
  base = base.replaceAll(_illegalChars, '_');
  base = base.replaceAll(RegExp(r'^[.\s]+'), '');
  base = base.replaceAll(RegExp(r'[.\s]+$'), '');
  if (base.isEmpty) return fallback;
  if (_windowsReserved.hasMatch(base)) base = '_$base';

  if (base.length > _maxFileNameLength) {
    final ext = p.extension(base);
    final keepExt = ext.length <= 16 ? ext : '';
    base = base.substring(0, _maxFileNameLength - keepExt.length) + keepExt;
  }
  return base;
}

/// Returns a path in [directory] for [fileName] that doesn't exist yet,
/// adding ` (1)`, ` (2)`, ... before the extension if needed.
///
/// [fileName] is sanitized first, so the result is always inside [directory].
Future<String> uniqueFilePath(String directory, String fileName) async {
  final safe = sanitizeFileName(fileName);
  final stem = p.basenameWithoutExtension(safe);
  final ext = p.extension(safe);
  var candidate = p.join(directory, safe);
  for (var i = 1; await File(candidate).exists(); i++) {
    candidate = p.join(directory, '$stem ($i)$ext');
  }
  return candidate;
}

/// The kind of media a file is, used to choose how a message renders.
enum FileKind {
  image,
  video,
  audio,
  file;

  /// The value stored in `ChatMessage.type` and sent on the wire.
  String get wireName => name;
}

const Set<String> _imageExts = {
  'jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'heic', 'heif', 'tiff', //
};
const Set<String> _videoExts = {
  'mp4', 'mov', 'avi', 'mkv', 'webm', 'flv', 'wmv', '3gp', 'm4v', //
};
const Set<String> _audioExts = {
  'mp3', 'wav', 'aac', 'ogg', 'm4a', 'flac', 'amr', 'opus', 'wma', 'aiff',
  'alac', //
};

/// Classifies a file by its extension.
FileKind fileKindFromPath(String path) {
  final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
  if (_imageExts.contains(ext)) return FileKind.image;
  if (_videoExts.contains(ext)) return FileKind.video;
  if (_audioExts.contains(ext)) return FileKind.audio;
  return FileKind.file;
}
