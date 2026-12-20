import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:material_ui/material_ui.dart';

/// The most time between two messages from the same side for their
/// bubbles to be drawn as one group.
const bubbleGroupGap = Duration(minutes: 5);

/// Whether [newer] continues the group [older] started: same side, same
/// day, at most [bubbleGroupGap] apart, and neither is a notice from the
/// app. Grouped bubbles sit closer together and only the last has a tail.
bool sameBubbleGroup(MessageRow older, MessageRow newer) =>
    older.outgoing == newer.outgoing &&
    older.kind != MessageKind.system &&
    newer.kind != MessageKind.system &&
    isSameDay(older.createdAt, newer.createdAt) &&
    newer.createdAt.difference(older.createdAt) <= bubbleGroupGap;

/// Where a bubble sits in its group.
typedef BubbleGroupPosition = ({bool first, bool last});

/// A single bubble that is a group of its own.
const BubbleGroupPosition soloBubble = (first: true, last: true);

/// The outline of a chat bubble: rounded, with the corners on the sender's
/// side tighter where the bubble joins others in its group, and a small
/// curved tail at the bottom of the last one.
///
/// The tail is drawn outside the box, [tailWidth] past its side, so leave
/// that much room next to the bubble.
class BubbleShape extends ShapeBorder {
  const BubbleShape({required this.outgoing, this.position = soloBubble});

  final bool outgoing;
  final BubbleGroupPosition position;

  static const double radius = Radii.l;

  /// Corners where a bubble meets another of its group.
  static const double joinRadius = Spacing.xs;
  static const double tailWidth = 6;
  static const double tailHeight = 10;

  bool get tail => position.last;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  BorderRadius _radii() {
    const big = Radius.circular(radius);
    const join = Radius.circular(joinRadius);
    final top = position.first ? big : join;
    final bottom = tail ? Radius.zero : join;
    return outgoing
        ? BorderRadius.only(
            topLeft: big,
            bottomLeft: big,
            topRight: top,
            bottomRight: bottom,
          )
        : BorderRadius.only(
            topRight: big,
            bottomRight: big,
            topLeft: top,
            bottomLeft: bottom,
          );
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final path = Path()..addRRect(_radii().toRRect(rect));
    if (tail) {
      // A hook that curves out from the side to a point on the bottom line.
      final x = outgoing ? rect.right : rect.left;
      final out = outgoing ? tailWidth : -tailWidth;
      final y = rect.bottom;
      path
        ..moveTo(x, y - tailHeight)
        ..quadraticBezierTo(x, y, x + out, y)
        ..lineTo(x, y)
        ..close();
    }
    return path;
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_radii().toRRect(rect));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is BubbleShape &&
      other.outgoing == outgoing &&
      other.position == position;

  @override
  int get hashCode => Object.hash(outgoing, position);
}

/// Space above a bubble: a gap before a new group, a hairline inside one.
double bubbleTopGap(BubbleGroupPosition position) =>
    position.first ? Spacing.s : Spacing.xxs;
