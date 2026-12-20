import 'dart:io';
import 'dart:math' as math;

import 'package:airchat/app/theme/chat_colors.dart';
import 'package:material_ui/material_ui.dart';

/// The backgrounds a chat can have, chosen in Settings → Appearance and
/// stored by id (`SettingsKeys.chatWallpaper`). See
/// docs/architecture/design-system.md#chat-background.
abstract final class ChatWallpapers {
  /// Small line icons scattered in the theme's colour. The default.
  static const doodles = 'doodles';

  /// The page colour alone.
  static const plain = 'plain';

  /// A photo the user picked.
  static const photo = 'photo';

  /// Soft colours laid over the page colour, so they suit light and dark.
  static const tints = <String, Color>{
    'tint:blue': Color(0xFF2F80ED),
    'tint:green': Color(0xFF2E9E5B),
    'tint:sand': Color(0xFFC8954A),
    'tint:rose': Color(0xFFD9537A),
    'tint:violet': Color(0xFF7E57C2),
  };

  /// Every choice but [photo], in the order the picker shows them.
  static List<String> get presets => [doodles, plain, ...tints.keys];

  static bool isKnown(String id) =>
      id == doodles || id == plain || id == photo || tints.containsKey(id);

  /// The name shown under a choice.
  static String label(String id) => switch (id) {
    doodles => 'Doodles',
    plain => 'Plain',
    photo => 'Photo',
    'tint:blue' => 'Blue',
    'tint:green' => 'Green',
    'tint:sand' => 'Sand',
    'tint:rose' => 'Rose',
    'tint:violet' => 'Violet',
    _ => 'Doodles',
  };

  /// The colour behind the messages for [id] (under the doodles or photo).
  static Color background(String id, ColorScheme scheme) {
    final tint = tints[id];
    if (tint == null) return scheme.surface;
    final dark = scheme.brightness == Brightness.dark;
    return Color.alphaBlend(
      tint.withValues(alpha: dark ? 0.16 : 0.13),
      scheme.surface,
    );
  }

  /// How dark a photo is made in dark mode, so it doesn't glare and the
  /// bubbles stand out.
  static const double darkModeDim = 0.4;
}

/// Gives [child] the chat colours that suit background [id]: in light
/// mode, on a colour or a photo, their bubbles are white (the usual light
/// grey would melt into a tint), as in other messengers.
class ChatWallpaperColors extends StatelessWidget {
  const ChatWallpaperColors({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  static bool whiteIncoming(String id, Brightness brightness) =>
      brightness == Brightness.light &&
      (id == ChatWallpapers.photo || ChatWallpapers.tints.containsKey(id));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!whiteIncoming(id, theme.brightness)) return child;
    final chat = ChatColors.of(context);
    return Theme(
      data: theme.copyWith(
        extensions: [
          ...theme.extensions.values.where((e) => e is! ChatColors),
          chat.copyWith(
            incomingBubble: theme.colorScheme.surfaceContainerLowest,
          ),
        ],
      ),
      child: child,
    );
  }
}

/// A chat background: [id] from [ChatWallpapers], filling its space.
///
/// Paints once, in its own layer, so scrolling messages over it doesn't
/// repaint it. A photo that can't be read falls back to the doodles.
class ChatWallpaperView extends StatelessWidget {
  const ChatWallpaperView({
    super.key,
    required this.id,
    this.photoPath,
    this.doodleScale = 1,
  });

  final String id;
  final String? photoPath;

  /// Smaller doodles for the previews in Settings.
  final double doodleScale;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final doodles = DecoratedBox(
      decoration: BoxDecoration(color: scheme.surface),
      child: CustomPaint(
        painter: DoodlePainter(
          color: scheme.primary.withValues(alpha: dark ? 0.10 : 0.08),
          scale: doodleScale,
        ),
        child: const SizedBox.expand(),
      ),
    );
    final Widget child = switch (id) {
      ChatWallpapers.photo when photoPath != null => Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            File(photoPath!),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => doodles,
          ),
          if (dark)
            const ColoredBox(
              color: Color.fromRGBO(0, 0, 0, ChatWallpapers.darkModeDim),
            ),
        ],
      ),
      _
          when id == ChatWallpapers.plain ||
              ChatWallpapers.tints.containsKey(id) =>
        ColoredBox(
          color: ChatWallpapers.background(id, scheme),
          child: const SizedBox.expand(),
        ),
      _ => doodles,
    };
    return RepaintBoundary(child: child);
  }
}

/// Line icons scattered in a tile that repeats without visible seams.
class DoodlePainter extends CustomPainter {
  DoodlePainter({required this.color, this.scale = 1});

  final Color color;
  final double scale;

  /// The repeating tile, in logical pixels at scale 1.
  static const double tile = 220;

  static const _icons = [
    Icons.chat_bubble_outline_rounded,
    Icons.favorite_border_rounded,
    Icons.wifi_rounded,
    Icons.send_outlined,
    Icons.photo_camera_outlined,
    Icons.music_note_outlined,
    Icons.emoji_emotions_outlined,
    Icons.call_outlined,
    Icons.attach_file_rounded,
    Icons.star_border_rounded,
    Icons.cloud_outlined,
    Icons.mic_none_rounded,
    Icons.lock_outline_rounded,
    Icons.videocam_outlined,
  ];

  /// Where each icon sits in the tile: the same every time (fixed seed),
  /// spread out so none touch, also across the tile's edges.
  static final List<({IconData icon, Offset at, double size, double turn})>
  placements = _place();

  static List<({IconData icon, Offset at, double size, double turn})> _place() {
    final random = math.Random(7);
    const minGap = 50.0;
    final points = <Offset>[];
    var tries = 0;
    while (points.length < _icons.length && tries < 5000) {
      tries++;
      final p = Offset(random.nextDouble() * tile, random.nextDouble() * tile);
      final clear = points.every((q) {
        // Distance on a torus: the tile wraps around.
        var dx = (p.dx - q.dx).abs();
        var dy = (p.dy - q.dy).abs();
        dx = math.min(dx, tile - dx);
        dy = math.min(dy, tile - dy);
        return dx * dx + dy * dy >= minGap * minGap;
      });
      if (clear) points.add(p);
    }
    return [
      for (final (i, p) in points.indexed)
        (
          icon: _icons[i],
          at: p,
          size: 20 + random.nextDouble() * 8,
          turn: (random.nextDouble() - 0.5) * 0.8,
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final step = tile * scale;
    final painters = [
      for (final d in placements)
        TextPainter(
          text: TextSpan(
            text: String.fromCharCode(d.icon.codePoint),
            style: TextStyle(
              fontFamily: d.icon.fontFamily,
              package: d.icon.fontPackage,
              fontSize: d.size * scale,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Start one tile early so icons hanging over a tile's edge show.
    for (var y = -step; y < size.height; y += step) {
      for (var x = -step; x < size.width; x += step) {
        for (final (i, d) in placements.indexed) {
          final painter = painters[i];
          canvas
            ..save()
            ..translate(x + d.at.dx * scale, y + d.at.dy * scale)
            ..rotate(d.turn);
          painter.paint(
            canvas,
            Offset(-painter.width / 2, -painter.height / 2),
          );
          canvas.restore();
        }
      }
    }
    canvas.restore();
    for (final p in painters) {
      p.dispose();
    }
  }

  @override
  bool shouldRepaint(DoodlePainter old) =>
      old.color != color || old.scale != scale;
}
