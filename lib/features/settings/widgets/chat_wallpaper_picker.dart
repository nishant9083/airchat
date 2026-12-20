import 'package:airchat/app/providers/wallpaper_provider.dart';
import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/chat_wallpaper.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/chat/media_selection.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Settings → Appearance → Chat background: a row of previews, each a tiny
/// chat on that background. The last one picks a photo.
class ChatWallpaperPicker extends ConsumerWidget {
  const ChatWallpaperPicker({super.key});

  static const double tileWidth = 88;
  static const double tileHeight = 140;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallpaper = ref.watch(chatWallpaperProvider);
    final photo = wallpaper.photoPath;
    return SizedBox(
      height: tileHeight + 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        children: [
          for (final id in ChatWallpapers.presets)
            _Tile(
              id: id,
              selected: wallpaper.id == id,
              onTap: () => wallpaper.select(id),
            ),
          _Tile(
            id: ChatWallpapers.photo,
            photoPath: photo,
            selected: wallpaper.id == ChatWallpapers.photo,
            // A photo picked before: tap once to use it again, then again
            // to change it.
            onTap: photo != null && wallpaper.id != ChatWallpapers.photo
                ? () => wallpaper.select(ChatWallpapers.photo)
                : () => _pickPhoto(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _pickPhoto(BuildContext context, WidgetRef ref) async {
    final path = await pickOnePhoto();
    if (path == null) return;
    try {
      await ref.read(chatWallpaperProvider).setPhoto(path);
    } on Object {
      if (context.mounted) {
        SnackbarUtil.show(context, message: "Couldn't use that photo");
      }
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.id,
    required this.selected,
    required this.onTap,
    this.photoPath,
  });

  final String id;
  final bool selected;
  final VoidCallback onTap;
  final String? photoPath;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isPhoto = id == ChatWallpapers.photo;
    final emptyPhoto = isPhoto && photoPath == null;
    final label = ChatWallpapers.label(id);
    return Padding(
      padding: const EdgeInsets.only(right: Spacing.s),
      child: Semantics(
        button: true,
        selected: selected,
        label: emptyPhoto ? 'Choose a photo' : '$label background',
        // One node for the tile, with the tap the InkWell's would carry.
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          borderRadius: Radii.mediumAll,
          child: Column(
            children: [
              AnimatedContainer(
                duration: Durations.short4,
                width: ChatWallpaperPicker.tileWidth,
                height: ChatWallpaperPicker.tileHeight,
                decoration: BoxDecoration(
                  borderRadius: Radii.mediumAll,
                  border: Border.all(
                    color: selected ? scheme.primary : scheme.outlineVariant,
                    width: selected ? 3 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: Radii.mediumAll,
                  child: emptyPhoto
                      ? ColoredBox(
                          color: scheme.surfaceContainerHigh,
                          child: Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 32,
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            ChatWallpaperView(
                              id: id,
                              photoPath: photoPath,
                              doodleScale: 0.5,
                            ),
                            ChatWallpaperColors(
                              id: id,
                              child: const _MiniChat(),
                            ),
                            if (selected)
                              Positioned(
                                top: Spacing.xs,
                                right: Spacing.xs,
                                child: CircleAvatar(
                                  radius: 10,
                                  backgroundColor: scheme.primary,
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: scheme.onPrimary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                label,
                style: text.labelMedium?.copyWith(
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two tiny bubbles, theirs and yours, to show how a background reads.
class _MiniChat extends StatelessWidget {
  const _MiniChat();

  @override
  Widget build(BuildContext context) {
    final chat = ChatColors.of(context);
    Widget bubble(Color color, double width, Alignment side) => Align(
      alignment: side,
      child: Container(
        width: width,
        height: 14,
        margin: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(Radii.s),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(Spacing.s),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          bubble(chat.incomingBubble, 46, Alignment.centerLeft),
          bubble(chat.outgoingBubble, 38, Alignment.centerRight),
          bubble(chat.outgoingBubble, 52, Alignment.centerRight),
        ],
      ),
    );
  }
}
