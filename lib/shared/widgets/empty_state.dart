import 'package:airchat/app/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A centred picture, title, explanation and optional action, for lists
/// with nothing in them yet (or that failed to load, with [error]).
///
/// The picture is [icon] in a soft circle of the theme's colour, or
/// [illustration] when given. It fades and rises in gently.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.illustration,
    this.error = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  /// Shown instead of [icon] (the app's logo, for example).
  final Widget? illustration;

  /// Something went wrong: the circle takes the error colours.
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: EntranceFade(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                illustration ?? EmptyIcon(icon: icon, error: error),
                const SizedBox(height: Spacing.l),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Spacing.s),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (action != null) ...[
                  const SizedBox(height: Spacing.l),
                  action!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [icon] in a soft circle with a fainter ring around it: the picture of
/// an [EmptyState], also used on its own (the empty chat).
class EmptyIcon extends StatelessWidget {
  const EmptyIcon({
    super.key,
    required this.icon,
    this.error = false,
    this.size = 96,
  });

  final IconData icon;
  final bool error;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final container = error ? scheme.errorContainer : scheme.primaryContainer;
    // Dark containers are strong colours: mix them into the page so the
    // picture stays calm.
    final bg = scheme.brightness == Brightness.dark
        ? Color.alphaBlend(container.withValues(alpha: 0.55), scheme.surface)
        : container;
    final fg = error ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.1),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: bg.withValues(alpha: 0.4),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
          child: Icon(icon, size: size * 0.4, color: fg),
        ),
      ),
    );
  }
}

/// Fades [child] in while it rises a few pixels, once, when first shown.
/// Instant when the system asks for reduced motion.
class EntranceFade extends StatelessWidget {
  const EntranceFade({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Durations.medium4,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 12),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
