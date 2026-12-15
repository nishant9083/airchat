import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:material_ui/material_ui.dart';

/// A square thumbnail of a shared photo or video (contact info, gallery).
class MediaTile extends StatelessWidget {
  const MediaTile({super.key, required this.msg, required this.onTap});

  final MessageRow msg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isVideo = msg.kind == MessageKind.video;
    return ClipRRect(
      borderRadius: Radii.smallAll,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (isVideo)
                VideoThumbnail(
                  path: msg.filePath!,
                  showDuration: false,
                  decodeWidth: 240,
                )
              else
                Image.file(
                  File(msg.filePath!),
                  fit: BoxFit.cover,
                  cacheWidth: 240,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
              if (isVideo)
                const Center(
                  child: Icon(
                    Icons.play_circle_fill,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
