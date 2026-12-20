import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:material_ui/material_ui.dart';

/// Where a [BubbleMeta] is drawn, which decides its colours.
enum MetaPlacement {
  /// Inside a bubble, in the bubble's text colour.
  bubble,

  /// On a photo or video: white on a dark pill.
  overlay,

  /// Under a sticker or big emoji, which have no bubble: on a small pill.
  standalone,
}

/// The time, "edited", and for your own messages the delivery tick, drawn
/// in the corner of a bubble like other messengers do.
///
/// Problems (failed, waiting, transfers) are spelled out under the bubble
/// by [MessageStatusLine]; this only shows the icon.
class BubbleMeta extends StatelessWidget {
  const BubbleMeta({
    super.key,
    required this.msg,
    this.placement = MetaPlacement.bubble,
    this.foreground,
  });

  final MessageRow msg;
  final MetaPlacement placement;

  /// The bubble's text colour, for [MetaPlacement.bubble].
  final Color? foreground;

  static const double tickSize = 15;

  /// "2:05 PM", or "edited 2:05 PM".
  static String label(MessageRow msg) =>
      msg.editedAt != null && msg.deletedAt == null
      ? 'edited ${formatClock(msg.createdAt)}'
      : formatClock(msg.createdAt);

  static TextStyle? _textStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelSmall?.copyWith(height: 1.2);

  /// How wide the meta of [msg] is, to keep room for it at the end of the
  /// text it sits next to.
  static double widthOf(BuildContext context, MessageRow msg) {
    final painter = TextPainter(
      text: TextSpan(text: label(msg), style: _textStyle(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + (msg.outgoing ? Spacing.xxs + tickSize : 0);
    painter.dispose();
    return width;
  }

  /// An invisible span at the end of a text that keeps the last line clear
  /// of the meta. When the line is full, the span wraps and the meta gets a
  /// line of its own.
  static InlineSpan spacer(BuildContext context, MessageRow msg) => WidgetSpan(
    child: SizedBox(width: widthOf(context, msg) + Spacing.s, height: 1),
  );

  @override
  Widget build(BuildContext context) {
    final chat = ChatColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final base = switch (placement) {
      MetaPlacement.bubble =>
        (foreground ?? DefaultTextStyle.of(context).style.color!).withValues(
          alpha: 0.75,
        ),
      MetaPlacement.overlay => Colors.white,
      MetaPlacement.standalone => scheme.onSurfaceVariant,
    };
    final readColor = placement == MetaPlacement.standalone
        ? chat.tickRead
        : chat.tickReadOnBubble;

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label(msg), style: _textStyle(context)?.copyWith(color: base)),
        if (msg.outgoing) ...[
          const SizedBox(width: Spacing.xxs),
          // ✓ → ✓✓ → blue ✓✓: the new tick pops in over the old one.
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : Durations.medium2,
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.5, end: 1).animate(animation),
                child: child,
              ),
            ),
            child: _tick(base, readColor),
          ),
        ],
      ],
    );
    return switch (placement) {
      MetaPlacement.bubble => row,
      MetaPlacement.overlay => _pill(row, Colors.black45),
      MetaPlacement.standalone => _pill(row, scheme.surfaceContainerHigh),
    };
  }

  Widget _tick(Color base, Color readColor) {
    final failed =
        msg.delivery == DeliveryStatus.failed ||
        msg.transferState == TransferState.failed;
    final (IconData icon, Color color, String label) = failed
        ? (Icons.error_outline, base, 'Failed')
        : switch (msg.delivery) {
            DeliveryStatus.queued => (
              Icons.schedule,
              base,
              'Waiting for connection',
            ),
            DeliveryStatus.sending => (Icons.schedule, base, 'Sending'),
            DeliveryStatus.delivered => (Icons.done_all, base, 'Delivered'),
            DeliveryStatus.read => (Icons.done_all, readColor, 'Read'),
            _ => (Icons.done, base, 'Sent'),
          };
    return Icon(
      icon,
      key: ValueKey((icon, color)),
      size: tickSize,
      color: color,
      semanticLabel: label,
    );
  }

  static Widget _pill(Widget child, Color color) => DecoratedBox(
    decoration: BoxDecoration(color: color, borderRadius: Radii.mediumAll),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s - 2,
        vertical: Spacing.xxs,
      ),
      child: child,
    ),
  );
}
