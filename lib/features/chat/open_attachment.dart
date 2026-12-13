import 'package:airchat/app/router.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

/// Opens the attachment of [msg]: images and videos in the viewer (swiping
/// through the others of the same kind in [all]), other files in the
/// system's default app.
///
/// [all] may be in any order; the viewer shows them oldest first. Does
/// nothing until the file is fully received.
Future<void> openAttachment(
  BuildContext context,
  MessageRow msg,
  Iterable<MessageRow> all,
) async {
  if (!isAttachmentReady(msg)) return;
  switch (msg.kind) {
    case MessageKind.image:
    case MessageKind.video:
      final same =
          all
              .where(
                (m) =>
                    m.kind == msg.kind &&
                    m.filePath != null &&
                    isAttachmentReady(m),
              )
              .toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final paths = [for (final m in same) m.filePath!];
      final index = paths.indexOf(msg.filePath!);
      await context.openMedia(
        MediaViewerArgs(
          paths: index < 0 ? [msg.filePath!] : paths,
          initialIndex: index < 0 ? 0 : index,
          video: msg.kind == MessageKind.video,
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
      break;
  }
}
