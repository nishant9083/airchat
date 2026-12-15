import 'dart:io';
import 'dart:typed_data';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Desktop platforms: drag and drop, paste of files and images, the tray.
bool get isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// The message kind for a file from disk, by extension.
MessageKind messageKindForPath(String path) => switch (fileKindFromPath(path)) {
  FileKind.image => MessageKind.image,
  FileKind.video => MessageKind.video,
  FileKind.audio => MessageKind.audio,
  FileKind.file => MessageKind.file,
};

/// The paths that can be sent: existing regular files. Folders and missing
/// paths are dropped (folders aren't sent; zip them first).
List<String> sendablePaths(Iterable<String> paths) => [
  for (final path in paths)
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.file) path,
];

/// Asks before sending [paths] to [name]; dropping or pasting is easy to do
/// by accident. Returns whether to send.
Future<bool> confirmSendFiles(
  BuildContext context, {
  required String name,
  required List<String> paths,
  int skipped = 0,
}) async {
  final total = paths.fold<int>(0, (sum, f) => sum + File(f).lengthSync());
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        paths.length == 1
            ? 'Send to $name?'
            : 'Send ${paths.length} files to $name?',
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final f in paths)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(fileIconFor(f)),
                      title: Text(
                        p.basename(f),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(formatBytes(File(f).lengthSync())),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.s),
            Text(
              [
                'Total ${formatBytes(total)}',
                if (skipped > 0)
                  '$skipped folder${skipped == 1 ? '' : 's'} skipped',
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Send'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Confirms, then sends each file in [paths] to [peerId] as its own message.
Future<void> sendFilesWithConfirm(
  BuildContext context,
  ChatService chat, {
  required String peerId,
  required String name,
  required Iterable<String> paths,
}) async {
  final all = paths.toList();
  final files = sendablePaths(all);
  if (files.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Only files can be sent, not folders')),
    );
    return;
  }
  if (!await confirmSendFiles(
    context,
    name: name,
    paths: files,
    skipped: all.length - files.length,
  )) {
    return;
  }
  for (final f in files) {
    await chat.sendAttachment(
      peerId,
      sourcePath: f,
      name: p.basename(f),
      kind: messageKindForPath(f),
    );
  }
}

/// Writes a pasted image (PNG bytes) to a temporary file to send.
Future<String> savePastedImage(Uint8List png) =>
    saveImageBytes(png, label: 'Pasted image', extension: 'png');

/// Writes image [bytes] to a temporary file named after [label] and the
/// current date and time, to send.
Future<String> saveImageBytes(
  Uint8List bytes, {
  required String label,
  required String extension,
}) async {
  final dir = await Directory.systemTemp.createTemp('airchat_paste');
  final stamp = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name =
      '$label ${stamp.year}-${two(stamp.month)}-${two(stamp.day)} '
      '${two(stamp.hour)}.${two(stamp.minute)}.${two(stamp.second)}.$extension';
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes);
  return file.path;
}

/// What the keyboard may insert into the message field: GIFs and stickers
/// (Gboard, Samsung Keyboard), by MIME type, with the file extension each
/// is saved with.
const keyboardImageTypes = {
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/png': 'png',
  'image/jpeg': 'jpg',
};
