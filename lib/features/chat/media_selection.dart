import 'package:airchat/data/chat_service.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

/// Picking things to send. Every picker allows several at once and only
/// returns paths; the composer previews or confirms, then [sendFiles]
/// sends them. See docs/features/chat.md#attachments.

/// Photos and videos together, several at once: the system photo picker on
/// phones, a file dialog for pictures and videos on desktop.
Future<List<String>> pickGalleryMedia() async {
  if (isDesktop) {
    final files = await FilePicker.pickFiles(type: FileType.media);
    return [for (final f in files) ?f.path];
  }
  final picked = await ImagePicker().pickMultipleMedia();
  return [for (final f in picked) f.path];
}

/// One photo (for a chat background): the system photo picker on phones,
/// a file dialog for pictures on desktop. Null if nothing was picked.
Future<String?> pickOnePhoto() async {
  if (isDesktop) {
    final files = await FilePicker.pickFiles(type: FileType.image);
    return files.isEmpty ? null : files.first.path;
  }
  return (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;
}

/// Any files, or audio files only, several at once. Files the platform
/// can't give a path for (some cloud providers) are left out; [unreadable]
/// gets how many.
Future<List<String>> pickFiles({
  bool audio = false,
  void Function(int count)? unreadable,
}) async {
  final files = await FilePicker.pickFiles(
    type: audio ? FileType.audio : FileType.any,
  );
  final paths = [for (final f in files) ?f.path];
  if (paths.length < files.length) {
    unreadable?.call(files.length - paths.length);
  }
  return paths;
}

/// Sends [paths] to [peerId] in order, each as its own message, its kind
/// taken from the file's extension, with its caption from [captions] (by
/// path) if any. Photos and videos sent together show as an album (see
/// albums.dart); captioned ones stand on their own.
Future<void> sendFiles(
  ChatService chat,
  String peerId,
  Iterable<String> paths, {
  Map<String, String?> captions = const {},
}) async {
  for (final path in paths) {
    await chat.sendAttachment(
      peerId,
      sourcePath: path,
      name: p.basename(path),
      kind: messageKindForPath(path),
      caption: captions[path],
    );
  }
}
