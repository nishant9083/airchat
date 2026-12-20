import 'package:airchat/app/theme/chat_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Whether a peer can be reached right now.
enum Presence {
  /// An open, encrypted connection.
  connected,

  /// On the network, not connected yet.
  available,

  /// Not seen on the network.
  offline;

  String get label => switch (this) {
    connected => 'Connected',
    available => 'On this network',
    offline => 'Offline',
  };
}

/// A round avatar with the peer's initial and, optionally, a presence dot.
/// The colour is picked from the name, so each peer keeps one colour.
class PeerAvatar extends StatelessWidget {
  const PeerAvatar({
    super.key,
    required this.name,
    this.presence,
    this.radius = 22,
  });

  final String name;
  final Presence? presence;
  final double radius;

  /// The hues avatars are made from: distinct from each other, each turned
  /// into a soft background and a dark (light, in dark mode) letter.
  static const hues = [
    Color(0xFF1E88E5), // blue
    Color(0xFF00897B), // teal
    Color(0xFF43A047), // green
    Color(0xFFF9A825), // amber
    Color(0xFFF4511E), // orange
    Color(0xFFD81B60), // pink
    Color(0xFF8E24AA), // purple
    Color(0xFF3949AB), // indigo
  ];

  static final _cache = <(int, Brightness), (Color, Color)>{};

  /// Background and letter colour for [name], the same on every screen
  /// and every start (a stable hash of the name, not `hashCode`).
  static (Color background, Color foreground) colorsFor(
    String name,
    Brightness brightness,
  ) {
    var hash = 0x811c9dc5; // FNV-1a
    for (final unit in name.trim().toLowerCase().codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    final index = hash % hues.length;
    return _cache.putIfAbsent((index, brightness), () {
      final scheme = ColorScheme.fromSeed(
        seedColor: hues[index],
        brightness: brightness,
        // Vibrant pastels in light mode; in dark mode the vibrant
        // containers glare, so the calmer tonal spot.
        dynamicSchemeVariant: brightness == Brightness.light
            ? DynamicSchemeVariant.vibrant
            : DynamicSchemeVariant.tonalSpot,
      );
      return (scheme.primaryContainer, scheme.onPrimaryContainer);
    });
  }

  /// The first character of [name] (a whole emoji, not half of one), or ?.
  static String initialOf(String name) =>
      name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = colorsFor(name, scheme.brightness);
    final initial = initialOf(name);
    final dot = switch (presence) {
      Presence.connected => ChatColors.of(context).online,
      Presence.available => ChatColors.of(context).available,
      _ => null,
    };

    return Semantics(
      label: presence == null ? name : '$name, ${presence!.label}',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: radius * 2,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: radius,
              backgroundColor: bg,
              child: Text(
                initial,
                style: TextStyle(
                  color: fg,
                  fontSize: radius * 0.8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (dot != null)
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: radius * 0.6,
                  height: radius * 0.6,
                  decoration: BoxDecoration(
                    color: dot,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
