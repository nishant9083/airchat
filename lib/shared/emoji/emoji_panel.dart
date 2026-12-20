import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/chat/send_files.dart' show isDesktop;
import 'package:airchat/shared/widgets/anchored_panel.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The full emoji picker in the app's colours: categories, search, recently
/// used and skin tones. Emoji are drawn with the platform's own emoji font.
///
/// With [controller] the chosen emoji goes into that text field at the
/// cursor and backspace deletes from it (the composer). Without one, only
/// [onSelected] is called (reactions).
class EmojiPanel extends StatelessWidget {
  const EmojiPanel({
    super.key,
    this.controller,
    this.onSelected,
    this.height = 280,
  });

  final TextEditingController? controller;
  final ValueChanged<String>? onSelected;
  final double height;

  /// Roughly one emoji per 44 px, so a tap target never gets small.
  static int columnsFor(double width) => (width / 44).floor().clamp(6, 16);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final background = scheme.surfaceContainerLow;
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) => EmojiPicker(
          textEditingController: controller,
          onEmojiSelected: (_, emoji) => onSelected?.call(emoji.emoji),
          config: Config(
            height: height,
            // Android ships older emoji fonts than the picker's list: hide
            // the ones the phone would draw as boxes.
            checkPlatformCompatibility: !kIsWeb,
            emojiViewConfig: EmojiViewConfig(
              columns: columnsFor(constraints.maxWidth),
              emojiSizeMax: 28,
              backgroundColor: background,
              recentsLimit: 32,
              noRecents: Text(
                'No recent emoji',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            skinToneConfig: SkinToneConfig(
              dialogBackgroundColor: scheme.surfaceContainerHighest,
              indicatorColor: scheme.onSurfaceVariant,
              rememberSkinTone: true,
            ),
            categoryViewConfig: CategoryViewConfig(
              backgroundColor: background,
              indicatorColor: scheme.primary,
              iconColor: scheme.onSurfaceVariant,
              iconColorSelected: scheme.primary,
              backspaceColor: scheme.primary,
              dividerColor: scheme.outlineVariant,
              recentTabBehavior: RecentTabBehavior.RECENT,
            ),
            bottomActionBarConfig: BottomActionBarConfig(
              backgroundColor: background,
              buttonColor: background,
              buttonIconColor: scheme.onSurfaceVariant,
              showBackspaceButton: controller != null,
            ),
            searchViewConfig: SearchViewConfig(
              backgroundColor: background,
              buttonIconColor: scheme.onSurfaceVariant,
              hintText: 'Search emoji',
              inputTextStyle: textTheme.bodyLarge,
              hintTextStyle: textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks any emoji from the full picker. Completes with the emoji, or null
/// when dismissed.
///
/// On phones it is a bottom sheet. On desktop ([desktop]) it is a panel
/// beside [anchor] (the button that opened it).
Future<String?> pickEmoji(
  BuildContext context, {
  BuildContext? anchor,
  bool? desktop,
}) {
  if ((desktop ?? isDesktop) && anchor != null) {
    return showAnchoredPanel<String>(
      anchor: anchor,
      size: const Size(360, 420),
      builder: (context) => LayoutBuilder(
        builder: (context, constraints) => EmojiPanel(
          height: constraints.maxHeight,
          onSelected: (emoji) => Navigator.pop(context, emoji),
        ),
      ),
    );
  }
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: Spacing.s),
        child: EmojiPanel(
          height: (MediaQuery.sizeOf(context).height * 0.5).clamp(280, 420),
          onSelected: (emoji) => Navigator.pop(context, emoji),
        ),
      ),
    ),
  );
}
