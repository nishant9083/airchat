import 'package:material_ui/material_ui.dart';

/// The round button at the end of the composer: send, save an edit, or
/// record. Always [size] across, the same height as a one-line message
/// field, whichever it shows.
class ComposerButton extends StatelessWidget {
  const ComposerButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  static const double size = 48;

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filled(
    tooltip: tooltip,
    onPressed: onPressed,
    iconSize: 24,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(size),
      minimumSize: const Size.square(size),
      visualDensity: VisualDensity.standard,
      shape: const CircleBorder(),
    ),
    icon: Icon(icon),
  );
}
