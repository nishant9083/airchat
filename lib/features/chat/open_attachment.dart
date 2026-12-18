import 'package:airchat/app/router.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/media/viewer/media_item.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

/// Opens the attachment of [msg]: photos and videos in the viewer, where
/// you can swipe through the others in [all] (both kinds together, oldest
/// first), other files in the system's default app.
///
/// [all] may be in any order. Does nothing until the file is fully
/// received.
Future<void> openAttachment(
  BuildContext context,
  MessageRow msg,
  Iterable<MessageRow> all,
) async {
  if (!isAttachmentReady(msg)) return;
  switch (msg.kind) {
    case MessageKind.image:
    case MessageKind.video:
      bool visual(MessageRow m) =>
          (m.kind == MessageKind.image || m.kind == MessageKind.video) &&
          m.filePath != null &&
          isAttachmentReady(m);
      final same = all.where(visual).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      if (!same.any((m) => m.id == msg.id)) same.add(msg);
      await context.openMedia(
        MediaViewerArgs(
          items: [for (final m in same) mediaItemOf(m)],
          initialIndex: same.indexWhere((m) => m.id == msg.id),
          peerId: msg.peerId,
        ),
      );
    case MessageKind.file:
      final result = await OpenFile.open(msg.filePath!);
      if (result.type != ResultType.done && context.mounted) {
        SnackbarUtil.show(
          context,
          message: 'Could not open the file: ${result.message}',
        );
      }
    case MessageKind.text:
    case MessageKind.audio:
    case MessageKind.call:
    case MessageKind.system:
    // Stickers are seen in the chat; there's nothing more to open.
    case MessageKind.sticker:
      break;
  }
}

/// The viewer's item for a photo or video message.
MediaItem mediaItemOf(MessageRow m) => MediaItem(
  path: m.filePath!,
  id: m.id,
  video: m.kind == MessageKind.video,
  outgoing: m.outgoing,
  sentAt: m.createdAt,
  caption: m.body.isEmpty ? null : m.body,
);
