import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/chat/reaction_usage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The row of quick reactions that floats over a long-pressed message, with
/// a "+" for the full emoji picker.
///
/// [current] (this user's reaction) is highlighted; choosing it again
/// removes it, reported as `''` to [onReact].
class ReactionBar extends ConsumerWidget {
  const ReactionBar({
    super.key,
    required this.current,
    required this.onReact,
    required this.onMore,
  });

  final String? current;
  final ValueChanged<String> onReact;

  /// Opens the full picker; [anchor] is the "More reactions" button, for
  /// the picker to open beside on desktop.
  final ValueChanged<BuildContext> onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final emoji = [...ref.watch(reactionUsageProvider)];
    // Keep the user's reaction on the bar, so it can be taken back.
    if (current case final c? when c.isNotEmpty && !emoji.contains(c)) {
      emoji[emoji.length - 1] = c;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Durations.medium2,
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.scale(
        scale: 0.6 + 0.4 * t,
        child: Opacity(opacity: t.clamp(0, 1), child: child),
      ),
      child: Material(
        elevation: 6,
        color: scheme.surfaceContainerHigh,
        shadowColor: scheme.shadow,
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.xs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, e) in emoji.indexed)
                _Pop(
                  delay: i,
                  child: IconButton(
                    tooltip: e == current ? 'Remove $e' : 'React $e',
                    isSelected: e == current,
                    style:
                        IconButton.styleFrom(
                          minimumSize: const Size.square(48),
                          padding: EdgeInsets.zero,
                        ).copyWith(
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? scheme.secondaryContainer
                                : null,
                          ),
                        ),
                    onPressed: () => onReact(e == current ? '' : e),
                    icon: Text(e, style: const TextStyle(fontSize: 26)),
                  ),
                ),
              _Pop(
                delay: emoji.length,
                child: Builder(
                  builder: (context) => IconButton(
                    tooltip: 'More reactions',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: () => onMore(context),
                    icon: const Icon(Icons.add),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Each emoji pops in a moment after the one before it.
class _Pop extends StatelessWidget {
  const _Pop({required this.delay, required this.child});

  final int delay;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const step = 0.06;
    final start = (delay * step).clamp(0.0, 0.6);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Durations.long2,
      builder: (context, t, child) {
        final local = ((t - start) / (1 - start)).clamp(0.0, 1.0);
        return Transform.scale(
          scale: Curves.easeOutBack.transform(local),
          child: child,
        );
      },
      child: child,
    );
  }
}
