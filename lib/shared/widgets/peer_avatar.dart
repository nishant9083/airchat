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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = [
      (scheme.primaryContainer, scheme.onPrimaryContainer),
      (scheme.secondaryContainer, scheme.onSecondaryContainer),
      (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    ];
    final (bg, fg) =
        palette[name.codeUnits.fold(0, (a, b) => a + b) % palette.length];
    final initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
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
