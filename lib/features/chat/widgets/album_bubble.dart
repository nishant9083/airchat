import 'dart:io';

import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/albums.dart';
import 'package:airchat/features/chat/widgets/bubble_meta.dart';
import 'package:airchat/features/chat/widgets/bubble_shape.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:airchat/shared/media/viewer/media_item.dart';
import 'package:material_ui/material_ui.dart';

/// Photos and videos sent together, as one grid in one bubble (see
/// [groupIntoEntries]). Each tile is its own message: tapping opens it in
/// the viewer, long-pressing selects or reacts to it.
class AlbumBubble extends StatelessWidget {
  const AlbumBubble({
    super.key,
    required this.album,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.onRetry,
    this.onCancel,
    this.onReactionTap,
    this.position = soloBubble,
  });

  /// Width of the grid on roomy screens.
  static const double width = 300;
  static const double gap = 2;

  final AlbumEntry album;

  /// Ids of selected (or highlighted) messages.
  final Set<String> selected;
  final void Function(MessageRow msg) onTap;
  final void Function(MessageRow msg) onLongPress;

  /// Sends the album's failed or cancelled photos again.
  final void Function(List<MessageRow> msgs)? onRetry;

  /// Cancels the album's unfinished transfers.
  final void Function(List<MessageRow> msgs)? onCancel;
  final void Function(MessageRow msg, String emoji)? onReactionTap;

  /// Where the album sits in a run of messages from the same side.
  final BubbleGroupPosition position;

  @override
  Widget build(BuildContext context) {
    final chat = ChatColors.of(context);
    final me = album.outgoing;
    final reacted = [
      for (final m in album.items)
        if (m.myReaction != null || m.theirReaction != null) m,
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Spacing.l,
        bubbleTopGap(position),
        Spacing.l,
        0,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = (constraints.maxWidth * 0.8).clamp(0.0, width);
          return Column(
            crossAxisAlignment: me
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Semantics(
                label: '${album.items.length} photos and videos',
                container: true,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: me ? chat.outgoingBubble : chat.incomingBubble,
                    shape: BubbleShape(outgoing: me, position: position),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(Spacing.xs),
                    child: ClipRRect(
                      borderRadius: Radii.mediumAll,
                      child: SizedBox(
                        width: w - Spacing.xs * 2,
                        child: Stack(
                          children: [
                            _grid(),
                            PositionedDirectional(
                              end: Spacing.s,
                              bottom: Spacing.s,
                              child: BubbleMeta(
                                msg: albumMetaMessage(album),
                                placement: MetaPlacement.overlay,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (reacted.isNotEmpty)
                Wrap(
                  spacing: Spacing.xs,
                  children: [
                    for (final m in reacted)
                      ReactionChips(
                        key: ValueKey('r${m.id}'),
                        msg: m,
                        onTap: onReactionTap == null
                            ? null
                            : (e) => onReactionTap!(m, e),
                      ),
                  ],
                ),
              _AlbumStatus(album: album, onRetry: onRetry, onCancel: onCancel),
            ],
          );
        },
      ),
    );
  }

  Widget _grid() => LayoutBuilder(
    builder: (context, constraints) {
      final w = constraints.maxWidth;
      final rows = albumRows(album.items.length);
      // Index of each row's first tile.
      final starts = [0];
      for (final count in rows) {
        starts.add(starts.last + count);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (r, count) in rows.indexed) ...[
            if (r > 0) const SizedBox(height: gap),
            SizedBox(
              // One wide tile is a banner; smaller ones are square.
              height: count == 1 ? w * 0.6 : (w - gap * (count - 1)) / count,
              child: Row(
                children: [
                  for (var c = 0; c < count; c++) ...[
                    if (c > 0) const SizedBox(width: gap),
                    Expanded(child: _tile(album.items[starts[r] + c])),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _tile(MessageRow m) => _Tile(
    key: ValueKey(m.id),
    msg: m,
    selected: selected.contains(m.id),
    onTap: () => onTap(m),
    onLongPress: () => onLongPress(m),
  );
}

/// One photo or video in an album, with its transfer state on top.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.msg,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final MessageRow msg;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ready = isAttachmentReady(msg) && msg.filePath != null;
    final video = msg.kind == MessageKind.video;
    final state = msg.transferState;
    final failed =
        state == TransferState.failed || msg.delivery == DeliveryStatus.failed;

    final Widget picture = !ready
        ? ColoredBox(
            color: scheme.surfaceContainerHighest,
            child: Icon(
              video ? Icons.movie_outlined : Icons.image_outlined,
              color: scheme.onSurfaceVariant,
            ),
          )
        : Hero(
            tag: mediaHeroTag(msg.id),
            child: video
                ? VideoThumbnail(path: msg.filePath!, decodeWidth: 360)
                : Image.file(
                    File(msg.filePath!),
                    fit: BoxFit.cover,
                    cacheWidth: 360,
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: scheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
          );

    final Widget? overlay = switch (state) {
      TransferState.inProgress => CircularProgressIndicator(
        value: msg.transferProgress,
        color: Colors.white,
        backgroundColor: Colors.white24,
      ),
      TransferState.paused => const Icon(
        Icons.pause_circle_outline,
        color: Colors.white,
      ),
      TransferState.canceled => const Icon(Icons.block, color: Colors.white),
      _ when failed => const Icon(Icons.error_outline, color: Colors.white),
      _ when video && ready => const CircleAvatar(
        radius: 18,
        backgroundColor: Colors.black54,
        child: Icon(Icons.play_arrow_rounded, color: Colors.white),
      ),
      _ => null,
    };
    final dim =
        state == TransferState.inProgress ||
        state == TransferState.paused ||
        state == TransferState.canceled ||
        failed;

    return Semantics(
      button: true,
      selected: selected,
      label: [
        if (video) 'Video' else if (isGif(msg)) 'GIF' else 'Photo',
        if (state == TransferState.inProgress && msg.transferProgress != null)
          '${(msg.transferProgress! * 100).floor()}%',
        if (state == TransferState.paused) 'paused',
        if (state == TransferState.canceled) 'cancelled',
        if (failed) 'failed',
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture,
            if (isGif(msg) && ready) const GifBadge(),
            if (dim) const ColoredBox(color: Colors.black38),
            if (overlay != null) Center(child: overlay),
            if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.3),
                  border: Border.all(color: scheme.primary, width: 3),
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(Spacing.xs),
                    child: Icon(Icons.check_circle, color: scheme.onPrimary),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Under an album: "Sending 2 of 5" while photos are on their way, a
/// retry for failed ones, otherwise nothing (the time and ticks are on the
/// grid).
class _AlbumStatus extends StatelessWidget {
  const _AlbumStatus({required this.album, this.onRetry, this.onCancel});

  final AlbumEntry album;
  final void Function(List<MessageRow>)? onRetry;
  final void Function(List<MessageRow>)? onCancel;

  @override
  Widget build(BuildContext context) {
    final items = album.items;
    final failed = [
      for (final m in items)
        if (m.transferState == TransferState.failed ||
            m.transferState == TransferState.canceled ||
            m.delivery == DeliveryStatus.failed)
          m,
    ];
    final unfinished = [
      for (final m in items)
        if (m.transferState == TransferState.inProgress ||
            m.transferState == TransferState.paused)
          m,
    ];

    if (unfinished.isNotEmpty) {
      final scheme = Theme.of(context).colorScheme;
      final style = Theme.of(
        context,
      ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
      final done = items.length - unfinished.length - failed.length;
      final paused = unfinished.every(
        (m) => m.transferState == TransferState.paused,
      );
      return Padding(
        padding: const EdgeInsets.only(
          top: Spacing.xxs,
          left: Spacing.xs,
          right: Spacing.xs,
        ),
        child: StatusPill(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                paused
                    ? 'Paused · $done of ${items.length} · resumes when connected'
                    : '${album.outgoing ? 'Sending' : 'Receiving'} '
                          '$done of ${items.length}',
                style: style,
              ),
              if (onCancel != null)
                IconButton(
                  onPressed: () => onCancel!(unfinished),
                  tooltip: 'Cancel the rest',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.close_rounded, color: style?.color),
                ),
            ],
          ),
        ),
      );
    }

    if (failed.isNotEmpty) {
      return MessageStatusLine(
        msg: failed.first,
        timeInBubble: true,
        onRetry: album.outgoing && onRetry != null
            ? () => onRetry!(failed)
            : null,
      );
    }

    final queued = albumMetaMessage(album);
    return MessageStatusLine(msg: queued, timeInBubble: true);
  }
}

/// The message whose time and ticks stand for [album]: the newest one's
/// time with the ticks of the least far along (all were sent together; the
/// album is "read" once every photo is).
MessageRow albumMetaMessage(AlbumEntry album) {
  final items = album.items;
  final shown = album.outgoing
      ? items.reduce((a, b) => _rank(b.delivery) < _rank(a.delivery) ? b : a)
      : album.newest;
  return shown.copyWith(createdAt: album.newest.createdAt);
}

/// How far along an outgoing message is, for picking the album's ticks.
int _rank(DeliveryStatus d) => switch (d) {
  DeliveryStatus.queued => 0,
  DeliveryStatus.sending => 1,
  DeliveryStatus.sent || DeliveryStatus.received || DeliveryStatus.failed => 2,
  DeliveryStatus.delivered => 3,
  DeliveryStatus.read => 4,
};
