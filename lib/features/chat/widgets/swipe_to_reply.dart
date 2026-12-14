import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Drag a message sideways to reply to it, as in most chat apps.
///
/// The message follows the finger towards the reading direction's end (right
/// in left-to-right languages), a reply icon fades in behind it, and past
/// [threshold] the phone ticks once. Letting go there calls [onReply]; the
/// message springs back either way. Only touch and stylus drags count, so a
/// mouse drag on desktop still selects text or does nothing.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
    this.threshold = 64,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  /// How far, in logical pixels, the message has to travel to reply.
  final double threshold;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  /// The message's visible offset, in pixels, always >= 0.
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );

  /// How far the finger has moved, before resistance is applied.
  double _drag = 0;
  bool _armed = false;

  @override
  void didUpdateWidget(SwipeToReply old) {
    super.didUpdateWidget(old);
    // Switched off mid-drag (selection mode began): the drag callbacks are
    // gone, so put the message back here instead of leaving it shifted.
    if (old.enabled && !widget.enabled && _offset.value != 0) {
      _armed = false;
      _end();
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  /// Follows the finger up to [threshold], then moves at a fifth of the
  /// speed, so the message can't be dragged far off the screen.
  double _visible(double drag) {
    final t = widget.threshold;
    final past = drag - t;
    return (drag <= t ? drag : t + past * 0.2).clamp(0, t * 1.6);
  }

  void _start(DragStartDetails _) {
    _offset.stop();
    _drag = _offset.value;
    _armed = _drag >= widget.threshold;
  }

  void _update(DragUpdateDetails d) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final delta = rtl ? -d.primaryDelta! : d.primaryDelta!;
    _drag = (_drag + delta).clamp(0, double.infinity);
    _offset.value = _visible(_drag);
    final armed = _drag >= widget.threshold;
    if (armed && !_armed) HapticFeedback.lightImpact();
    _armed = armed;
  }

  void _end([DragEndDetails? _]) {
    if (_armed) widget.onReply();
    _armed = false;
    _drag = 0;
    _offset.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Disabled only drops the callbacks: the tree keeps its shape, so the
    // message keeps its state when selection mode switches swiping off.
    final on = widget.enabled;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      customSemanticsActions: on
          ? {const CustomSemanticsAction(label: 'Reply'): widget.onReply}
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
        onHorizontalDragStart: on ? _start : null,
        onHorizontalDragUpdate: on ? _update : null,
        onHorizontalDragEnd: on ? _end : null,
        onHorizontalDragCancel: on ? _end : null,
        child: AnimatedBuilder(
          animation: _offset,
          child: widget.child,
          builder: (context, child) {
            final dx = _offset.value;
            final progress = (dx / widget.threshold).clamp(0.0, 1.0);
            // Same tree at rest and while dragging, so the message keeps
            // its state (a playing voice note, say) when a swipe starts.
            return Stack(
              // Pass the list's full width through: a loose Stack would
              // shrink the message and lose its left/right alignment.
              fit: StackFit.passthrough,
              children: [
                if (dx > 0)
                  PositionedDirectional(
                    start: 12,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Opacity(
                        opacity: progress,
                        child: Transform.scale(
                          scale: 0.6 + 0.4 * progress,
                          child: CircleAvatar(
                            radius: 16,
                            backgroundColor: scheme.surfaceContainerHighest,
                            child: Icon(
                              Icons.reply,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.translate(
                  key: const ValueKey('message'),
                  offset: Offset(rtl ? -dx : dx, 0),
                  child: child,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
