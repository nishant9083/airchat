import 'dart:math' as math;

import 'package:airchat/app/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [builder] in a floating panel beside [anchor] (the button or
/// message it belongs to): the desktop stand-in for a bottom sheet.
///
/// The panel opens above the anchor when it fits there, otherwise below it
/// (or wherever there is more room), lined up with the anchor's left edge,
/// or its right edge when the anchor is in the right half of the window,
/// and kept inside the window. It is [size] at most and shrinks to fit;
/// what [builder] returns gets that size exactly. Esc or a click outside
/// closes it; it completes with what it was popped with, or null.
Future<T?> showAnchoredPanel<T>({
  required BuildContext anchor,
  required Size size,
  required WidgetBuilder builder,
  String barrierLabel = 'Close',
}) {
  final navigator = Navigator.of(anchor);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = Rect.fromPoints(
    box.localToGlobal(Offset.zero, ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  return navigator.push(
    _AnchoredPanelRoute<T>(
      anchorRect: rect,
      preferredSize: size,
      builder: builder,
      barrierLabel: barrierLabel,
      themes: InheritedTheme.capture(from: anchor, to: navigator.context),
    ),
  );
}

class _AnchoredPanelRoute<T> extends PopupRoute<T> {
  _AnchoredPanelRoute({
    required this.anchorRect,
    required this.preferredSize,
    required this.builder,
    required this.barrierLabel,
    required this.themes,
  });

  final Rect anchorRect;
  final Size preferredSize;
  final WidgetBuilder builder;
  final CapturedThemes themes;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => Durations.short4;

  @override
  Duration get reverseTransitionDuration => Durations.short2;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Easing.emphasizedDecelerate,
      reverseCurve: Easing.emphasizedAccelerate,
    );
    return CustomSingleChildLayout(
      delegate: AnchoredPanelLayout(
        anchor: anchorRect,
        preferred: preferredSize,
        insets: media.padding + media.viewInsets,
      ),
      child: FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.95, end: 1.0).animate(curved),
          child: themes.wrap(
            Builder(
              builder: (context) => Material(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                elevation: 3,
                shape: const RoundedRectangleBorder(
                  borderRadius: Radii.largeAll,
                ),
                clipBehavior: Clip.antiAlias,
                child: builder(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where an anchored panel goes: see [showAnchoredPanel].
@visibleForTesting
class AnchoredPanelLayout extends SingleChildLayoutDelegate {
  AnchoredPanelLayout({
    required this.anchor,
    required this.preferred,
    this.insets = EdgeInsets.zero,
  });

  /// The space between the anchor and the panel.
  static const gap = Spacing.s;

  /// The least space kept between the panel and the window's edges.
  static const margin = Spacing.s;

  final Rect anchor;
  final Size preferred;
  final EdgeInsets insets;

  Rect _area(Size window) =>
      insets.deflateRect(Offset.zero & window).deflate(margin);

  double _spaceAbove(Rect area) => anchor.top - gap - area.top;
  double _spaceBelow(Rect area) => area.bottom - anchor.bottom - gap;

  /// Above if it fits there, else below if it fits there, else the side
  /// with more room.
  bool _above(double height, Rect area) {
    final above = _spaceAbove(area);
    final below = _spaceBelow(area);
    if (height <= above) return true;
    if (height <= below) return false;
    return above >= below;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final area = _area(constraints.biggest);
    final room = _above(preferred.height, area)
        ? _spaceAbove(area)
        : _spaceBelow(area);
    final height = math.min(preferred.height, math.max(room, 0.0));
    final width = math.min(preferred.width, math.max(area.width, 0.0));
    return BoxConstraints.tight(Size(width, height));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final area = _area(size);
    final y = _above(childSize.height, area)
        ? anchor.top - gap - childSize.height
        : anchor.bottom + gap;
    final x = anchor.center.dx > size.width / 2
        ? anchor.right - childSize.width
        : anchor.left;
    return Offset(
      x.clamp(area.left, math.max(area.left, area.right - childSize.width)),
      y.clamp(area.top, math.max(area.top, area.bottom - childSize.height)),
    );
  }

  @override
  bool shouldRelayout(AnchoredPanelLayout old) =>
      anchor != old.anchor ||
      preferred != old.preferred ||
      insets != old.insets;
}
