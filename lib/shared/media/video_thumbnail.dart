import 'package:airchat/shared/media/video_thumbnails.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A video's still image with its length in the corner, or a plain icon
/// until the still is ready. Fills its parent (cover).
class VideoThumbnail extends ConsumerWidget {
  const VideoThumbnail({
    super.key,
    required this.path,
    this.showDuration = true,
    this.decodeWidth = 480,
  });

  final String path;
  final bool showDuration;

  /// Width to decode the still at; the bubble and the grid need little.
  final int decodeWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = ref.watch(videoThumbProvider(path)).value;
    final duration = thumb?.duration;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (thumb != null)
          Image.file(
            thumb.image,
            fit: BoxFit.cover,
            cacheWidth: decodeWidth,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const _Placeholder(),
          )
        else
          const _Placeholder(),
        if (showDuration && duration != null)
          PositionedDirectional(
            start: 6,
            bottom: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      formatDuration(duration),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// `m:ss`, or `h:mm:ss` from an hour.
String formatDuration(Duration d) {
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (d.inHours > 0) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours}:$m:$s';
  }
  return '${d.inMinutes}:$s';
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black26,
    child: Center(
      child: Icon(
        Icons.movie_outlined,
        color: Colors.white.withValues(alpha: 0.7),
        size: 32,
      ),
    ),
  );
}
