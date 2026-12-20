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
///
/// At most four tiles show, in a 2x2 grid; with more, the fourth is
/// covered by "+N", which opens the whole album ([onShowAll]).
class AlbumBubble extends StatelessWidget {
  const AlbumBubble({
    super.key,
    required this.album,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.selecting = false,
    this.onShowAll,
    this.onSelectAll,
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

  /// Messages are being selected: tapping "+N" selects what it hides
  /// instead of opening the album.
  final bool selecting;

  /// Opens the whole album (the "+N" tile, or the reactions summary).
  final VoidCallback? onShowAll;

  /// Selects (or, when all are selected, unselects) the hidden items:
  /// long-pressing "+N", or tapping it while selecting.
  final void Function(List<MessageRow> msgs)? onSelectAll;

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
    bool hasReaction(MessageRow m) =>
        m.myReaction != null || m.theirReaction != null;
    final hidden = album.hidden;
    // Reactions to the tiles you can see get their own chips; those to the
    // hidden ones share one summary chip, so a big album can't grow a
    // wall of chips.
    final reacted = [
      for (final m in album.items.take(album.items.length - hidden.length))
        if (hasReaction(m)) m,
    ];
    final reactedHidden = [
      for (final m in hidden)
        if (hasReaction(m)) m,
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
              if (reacted.isNotEmpty || reactedHidden.isNotEmpty)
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
                    if (reactedHidden.isNotEmpty)
                      ReactionSummaryChip(
                        key: const ValueKey('r-hidden'),
                        msgs: reactedHidden,
                        onTap: onShowAll,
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
      final more = album.hiddenCount > 0;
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
                    Expanded(
                      child: more && starts[r] + c == albumGridMax - 1
                          ? _moreTile()
                          : _tile(album.items[starts[r] + c]),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _tile(MessageRow m) => AlbumTile(
    key: ValueKey(m.id),
    msg: m,
    selected: selected.contains(m.id),
    onTap: () => onTap(m),
    onLongPress: () => onLongPress(m),
  );

  Widget _moreTile() {
    final hidden = album.hidden;
    return _MoreTile(
      key: const ValueKey('more'),
      cover: hidden.first,
      hidden: hidden,
      selected: hidden.any((m) => selected.contains(m.id)),
      onTap: selecting ? () => onSelectAll?.call(hidden) : (onShowAll ?? () {}),
      onLongPress: () => onSelectAll?.call(hidden),
    );
  }
}

/// The fourth tile of a big album: its photo dimmed under "+N", with the
/// hidden items' transfers summed up as a ring around the count.
class _MoreTile extends StatelessWidget {
  const _MoreTile({
    super.key,
    required this.cover,
    required this.hidden,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final MessageRow cover;
  final List<MessageRow> hidden;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final unfinished = hidden.where(_unfinished).toList();
    final failed = hidden.where(_failed).length;
    // Each finished item counts whole, each running one by its progress.
    final progress = unfinished.isEmpty
        ? null
        : (hidden.length -
                  unfinished.length -
                  failed +
                  unfinished.fold(
                    0.0,
                    (a, m) => a + (m.transferProgress ?? 0),
                  )) /
              hidden.length;
    final count = Text(
      '+${hidden.length}',
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: [
        '${hidden.length} more, show all',
        if (unfinished.isNotEmpty) '${unfinished.length} still transferring',
        if (failed > 0) '$failed failed',
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AlbumTile(
              msg: cover,
              selected: false,
              decorated: false,
              onTap: onTap,
              onLongPress: onLongPress,
            ),
            const ColoredBox(color: Colors.black54),
            Center(
              child: progress == null
                  ? count
                  : SizedBox.square(
                      dimension: 64,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CircularProgressIndicator(
                            value: progress,
                            color: Colors.white,
                            backgroundColor: Colors.white24,
                          ),
                          Center(child: count),
                        ],
                      ),
                    ),
            ),
            if (failed > 0)
              const PositionedDirectional(
                top: Spacing.xs,
                end: Spacing.xs,
                child: Icon(Icons.error_outline, color: Colors.white, size: 20),
              ),
            if (selected) _SelectedMark(scheme: scheme),
          ],
        ),
      ),
    );
  }
}

bool _unfinished(MessageRow m) =>
    m.transferState == TransferState.inProgress ||
    m.transferState == TransferState.paused;

bool _failed(MessageRow m) =>
    m.transferState == TransferState.failed ||
    m.transferState == TransferState.canceled ||
    m.delivery == DeliveryStatus.failed;

/// The tint and tick on a selected tile.
class _SelectedMark extends StatelessWidget {
  const _SelectedMark({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => DecoratedBox(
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
  );
}

/// One photo or video of an album, with its transfer state on top: a
/// square in the grid ([fill]), or at its own shape, full width, in the
/// album's list ([AlbumPage]).
class AlbumTile extends StatelessWidget {
  const AlbumTile({
    super.key,
    required this.msg,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.fill = true,
    this.decorated = true,
    this.decodeWidth = 360,
  });

  final MessageRow msg;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// Fills its box, cropped (the grid); otherwise as wide as it can be
  /// and as tall as the photo's shape asks.
  final bool fill;

  /// Draws the transfer state and play button, and answers taps. Off for
  /// the cover under "+N", which is then only the picture.
  final bool decorated;

  /// Width to decode the picture at.
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ready = isAttachmentReady(msg) && msg.filePath != null;
    final video = msg.kind == MessageKind.video;
    final state = msg.transferState;
    final failed =
        state == TransferState.failed || msg.delivery == DeliveryStatus.failed;

    // Out of the grid, boxes with nothing of their own shape to go by
    // get a photo-like one.
    Widget shaped(Widget child) =>
        fill ? child : AspectRatio(aspectRatio: 4 / 3, child: child);
    Widget placeholder(IconData icon) => shaped(
      ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(icon, color: scheme.onSurfaceVariant),
      ),
    );

    final Widget picture = !ready
        ? placeholder(video ? Icons.movie_outlined : Icons.image_outlined)
        : Hero(
            tag: mediaHeroTag(msg.id),
            child: video
                ? shaped(
                    VideoThumbnail(
                      path: msg.filePath!,
                      decodeWidth: decodeWidth,
                    ),
                  )
                : Image.file(
                    File(msg.filePath!),
                    fit: fill ? BoxFit.cover : BoxFit.fitWidth,
                    width: fill ? null : double.infinity,
                    cacheWidth: decodeWidth,
                    errorBuilder: (_, _, _) =>
                        placeholder(Icons.broken_image_outlined),
                  ),
          );

    final Widget? overlay = !decorated
        ? null
        : switch (state) {
            TransferState.inProgress => CircularProgressIndicator(
              value: msg.transferProgress,
              color: Colors.white,
              backgroundColor: Colors.white24,
            ),
            TransferState.paused => const Icon(
              Icons.pause_circle_outline,
              color: Colors.white,
            ),
            TransferState.canceled => const Icon(
              Icons.block,
              color: Colors.white,
            ),
            _ when failed => const Icon(
              Icons.error_outline,
              color: Colors.white,
            ),
            _ when video && ready => const CircleAvatar(
              radius: 18,
              backgroundColor: Colors.black54,
              child: Icon(Icons.play_arrow_rounded, color: Colors.white),
            ),
            _ => null,
          };
    final dim =
        decorated &&
        (state == TransferState.inProgress ||
            state == TransferState.paused ||
            state == TransferState.canceled ||
            failed);

    // Under "+N" it's only a picture: the cover answers taps and speaks.
    if (!decorated) return picture;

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
          fit: fill ? StackFit.expand : StackFit.loose,
          children: [
            picture,
            if (isGif(msg) && ready && decorated) const GifBadge(),
            if (dim)
              const Positioned.fill(child: ColoredBox(color: Colors.black38)),
            if (overlay != null) Positioned.fill(child: Center(child: overlay)),
            if (selected) Positioned.fill(child: _SelectedMark(scheme: scheme)),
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
    final failed = items.where(_failed).toList();
    final unfinished = items.where(_unfinished).toList();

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
