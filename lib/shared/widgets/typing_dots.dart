import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Three dots that rise and fall in turn, after "typing". Still dots when
/// the system asks for reduced motion. Hidden from screen readers (the
/// text next to it says it).
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, required this.color, this.size = 4});

  final Color color;

  /// Diameter of one dot.
  final double size;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 5,
        height: size * 3,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (var i = 0; i < 3; i++) _dot(i, size)],
          ),
        ),
      ),
    );
  }

  Widget _dot(int i, double size) {
    // Each dot a third of a beat behind the one before; a bump, then rest.
    final t = (_controller.value - i * 0.18) % 1.0;
    final lift = t < 0.4 ? math.sin(t / 0.4 * math.pi) : 0.0;
    return Transform.translate(
      offset: Offset(0, -lift * size * 0.9),
      child: Opacity(
        opacity: 0.45 + 0.55 * lift,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
