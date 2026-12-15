import 'dart:io';

import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/transfer_meter.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/audio_player.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:airchat/shared/media/viewer/media_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Whether an attachment can be opened: sent by us, or fully received.
bool isAttachmentReady(MessageRow msg) =>
    msg.outgoing || msg.transferState == TransferState.completed;

bool _transferring(MessageRow msg) =>
    msg.transferState == TransferState.inProgress;

/// One message in a conversation: the bubble and the status line under it.
///
/// Colours come from [ChatColors]; see docs/features/chat.md.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.msg,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.onRetry,
    this.onQuoteTap,
    this.onCancel,
  });

  final MessageRow msg;
  final bool selected;

  /// Cancels a running or paused file transfer.
  final VoidCallback? onCancel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Tapping the quoted message of a reply (to jump to it).
  final void Function(String id)? onQuoteTap;

  /// Shown as "Tap to retry" on failed outgoing messages.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (msg.kind == MessageKind.system) return SystemNotice(msg: msg);
    final chat = ChatColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final me = msg.outgoing;
    final bg = me ? chat.outgoingBubble : chat.incomingBubble;
    final fg = me ? chat.onOutgoingBubble : chat.onIncomingBubble;
    const r = Radius.circular(Radii.l);
    const tail = Radius.circular(Spacing.xs);

    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.5)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        // Right-click selects too, like a long press.
        onSecondaryTap: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.l,
            vertical: Spacing.xxs,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: me
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (constraints.maxWidth * 0.8).clamp(0, 520),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.only(
                        topLeft: r,
                        topRight: r,
                        bottomLeft: me ? r : tail,
                        bottomRight: me ? tail : r,
                      ),
                    ),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: fg),
                      child: IconTheme.merge(
                        data: IconThemeData(color: fg),
                        child: msg.deletedAt != null
                            ? _Deleted(foreground: fg)
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (msg.replyToId case final id?)
                                    ReplyQuote(
                                      peerId: msg.peerId,
                                      id: id,
                                      foreground: fg,
                                      onTap: onQuoteTap == null
                                          ? null
                                          : () => onQuoteTap!(id),
                                    ),
                                  _Content(msg: msg, foreground: fg),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
                if (msg.myReaction != null || msg.theirReaction != null)
                  _Reactions(msg: msg),
                MessageStatusLine(
                  msg: msg,
                  onRetry: onRetry,
                  onCancel: onCancel,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a message deleted for everyone was.
class _Deleted extends StatelessWidget {
  const _Deleted({required this.foreground});

  final Color foreground;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Spacing.m,
      vertical: Spacing.s,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.block, size: 16, color: foreground.withValues(alpha: 0.7)),
        const SizedBox(width: Spacing.xs),
        Flexible(
          child: Text(
            'This message was deleted',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: foreground.withValues(alpha: 0.7),
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The message a reply answers, shown at the top of the reply's bubble.
class ReplyQuote extends ConsumerWidget {
  const ReplyQuote({
    super.key,
    required this.peerId,
    required this.id,
    required this.foreground,
    this.onTap,
  });

  final String peerId;
  final String id;
  final Color foreground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(messageProvider((peerId: peerId, id: id))).value;
    final theme = Theme.of(context);
    final peer = ref.watch(peerProvider(peerId)).value;
    final author = target == null
        ? null
        : target.outgoing
        ? 'You'
        : peer?.displayName ?? 'Them';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.xs, Spacing.xs, Spacing.xs, 0),
      child: Material(
        color: foreground.withValues(alpha: 0.08),
        borderRadius: Radii.smallAll,
        child: InkWell(
          onTap: target == null ? null : onTap,
          borderRadius: Radii.smallAll,
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: foreground, width: 3)),
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.s,
              vertical: Spacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (author != null)
                  Text(
                    author,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Text(
                  quoteText(target),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One line describing a quoted message.
String quoteText(MessageRow? m) => switch (m) {
  null => 'Original message not available',
  MessageRow(deletedAt: _?) => 'This message was deleted',
  MessageRow(kind: MessageKind.text) => m.body,
  MessageRow(kind: MessageKind.image) => 'Photo',
  MessageRow(kind: MessageKind.video) => 'Video',
  MessageRow(kind: MessageKind.audio) => 'Voice note',
  MessageRow(kind: MessageKind.file) => m.fileName ?? 'File',
  MessageRow(kind: MessageKind.call) => 'Call',
  MessageRow(kind: MessageKind.system) => m.body,
};

/// Reactions under a bubble: yours and theirs (one count if the same).
class _Reactions extends StatelessWidget {
  const _Reactions({required this.msg});

  final MessageRow msg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mine = msg.myReaction;
    final theirs = msg.theirReaction;
    final chips = <String>[
      if (mine != null && mine == theirs) '$mine 2' else ...[?theirs, ?mine],
    ];
    final label = [
      if (theirs != null) 'They reacted $theirs',
      if (mine != null) 'You reacted $mine',
    ].join(', ');
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: Spacing.xxs),
        child: Wrap(
          spacing: Spacing.xs,
          children: [
            for (final c in chips)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.s,
                  vertical: Spacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: Radii.mediumAll,
                  border: Border.all(color: scheme.surface, width: 1.5),
                ),
                child: Text(c, style: Theme.of(context).textTheme.labelMedium),
              ),
          ],
        ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.msg, required this.foreground});

  final MessageRow msg;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    switch (msg.kind) {
      case MessageKind.text:
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.m,
            vertical: Spacing.s,
          ),
          child: Text(
            msg.body,
            style: text.bodyLarge?.copyWith(color: foreground),
          ),
        );
      case MessageKind.image:
        return _Media(
          msg: msg,
          child: isAttachmentReady(msg) && msg.filePath != null
              // The viewer's page has the same tag: it grows out of here.
              ? Hero(
                  tag: mediaHeroTag(msg.id),
                  child: Image.file(
                    File(msg.filePath!),
                    fit: BoxFit.cover,
                    // Same size the viewer shows first, so it opens at once.
                    cacheWidth: 720,
                    errorBuilder: (_, _, _) => const _MediaPlaceholder(
                      icon: Icons.broken_image_outlined,
                    ),
                  ),
                )
              : const _MediaPlaceholder(icon: Icons.image_outlined),
        );
      case MessageKind.video:
        return _Media(
          msg: msg,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (isAttachmentReady(msg) && msg.filePath != null)
                Hero(
                  tag: mediaHeroTag(msg.id),
                  child: VideoThumbnail(path: msg.filePath!),
                )
              else
                const _MediaPlaceholder(icon: Icons.movie_outlined),
              if (isAttachmentReady(msg))
                const Center(
                  child: CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white),
                  ),
                ),
            ],
          ),
        );
      case MessageKind.audio:
        if (isAttachmentReady(msg) && msg.filePath != null) {
          return SizedBox(
            width: 280,
            child: AudioPlayerWidget(
              peerId: msg.peerId,
              filePath: msg.filePath!,
              isMe: msg.outgoing,
            ),
          );
        }
        return _FileRow(msg: msg, icon: Icons.mic_none_rounded);
      case MessageKind.file:
        return _FileRow(msg: msg, icon: fileIconFor(msg.fileName));
      case MessageKind.call:
        final missed = msg.callDuration == null || msg.callDuration!.isEmpty;
        final label = switch ((msg.outgoing, missed)) {
          (true, true) => 'Not answered',
          (true, false) => 'Outgoing call · ${msg.callDuration}',
          (false, true) => 'Missed call',
          (false, false) => 'Incoming call · ${msg.callDuration}',
        };
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.m,
            vertical: Spacing.s,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                missed
                    ? Icons.phone_missed_rounded
                    : (msg.outgoing
                          ? Icons.call_made_rounded
                          : Icons.call_received_rounded),
                size: 18,
              ),
              const SizedBox(width: Spacing.s),
              Text(label),
            ],
          ),
        );
      case MessageKind.system:
        return const SizedBox.shrink();
    }
  }
}

/// An image or video: fixed size, rounded, with transfer progress on top.
class _Media extends StatelessWidget {
  const _Media({required this.msg, required this.child});

  final MessageRow msg;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Spacing.xs),
    child: ClipRRect(
      borderRadius: Radii.mediumAll,
      child: SizedBox(
        width: 240,
        height: 240,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (_transferring(msg))
              ColoredBox(
                color: Colors.black38,
                child: Center(
                  child: CircularProgressIndicator(
                    value: msg.transferProgress,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _MediaPlaceholder extends StatelessWidget {
  const _MediaPlaceholder({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Icon(
      icon,
      size: 48,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// A file (or a voice note not received yet): icon, name, size and type,
/// and a progress bar while it transfers.
class _FileRow extends StatelessWidget {
  const _FileRow({required this.msg, required this.icon});

  final MessageRow msg;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final fg = DefaultTextStyle.of(context).style.color;
    final name = msg.fileName ?? 'File';
    final details = [
      if (msg.fileSize != null) formatBytes(msg.fileSize!),
      if (p.extension(name).length > 1)
        p.extension(name).substring(1).toUpperCase(),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.all(Spacing.m),
      child: SizedBox(
        width: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 32),
                const SizedBox(width: Spacing.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          style: text.bodySmall?.copyWith(
                            color: fg?.withValues(alpha: 0.75),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (_transferring(msg)) ...[
              const SizedBox(height: Spacing.s),
              LinearProgressIndicator(
                value: msg.transferProgress,
                color: fg,
                backgroundColor: fg?.withValues(alpha: 0.2),
                borderRadius: Radii.smallAll,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The icon for a file, by extension.
IconData fileIconFor(String? fileName) => switch (p
    .extension(fileName ?? '')
    .toLowerCase()) {
  '.pdf' => Icons.picture_as_pdf_outlined,
  '.doc' || '.docx' || '.odt' || '.rtf' => Icons.description_outlined,
  '.xls' || '.xlsx' || '.ods' || '.csv' => Icons.table_chart_outlined,
  '.ppt' || '.pptx' || '.odp' => Icons.slideshow_outlined,
  '.txt' || '.md' => Icons.article_outlined,
  '.zip' || '.rar' || '.7z' || '.tar' || '.gz' => Icons.folder_zip_outlined,
  '.mp3' || '.wav' || '.aac' || '.m4a' || '.ogg' => Icons.audio_file_outlined,
  '.apk' => Icons.android_outlined,
  _ => Icons.insert_drive_file_outlined,
};

/// The line under a bubble: time and delivery ticks, or what went wrong.
///
/// Ticks: ✓ sent, ✓✓ delivered, coloured ✓✓ read. Peers on protocol v1 send
/// no receipts, so their messages stay at ✓.
class MessageStatusLine extends StatelessWidget {
  const MessageStatusLine({
    super.key,
    required this.msg,
    this.onRetry,
    this.onCancel,
  });

  final MessageRow msg;
  final VoidCallback? onRetry;

  /// Shown as a cancel button while a file transfers or is paused.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final chat = ChatColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    Widget line(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(
        top: Spacing.xxs,
        left: Spacing.xs,
        right: Spacing.xs,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
    final time = Text(
      msg.editedAt != null && msg.deletedAt == null
          ? 'edited · ${formatClock(msg.createdAt)}'
          : formatClock(msg.createdAt),
      style: style,
    );

    Widget cancelButton() => IconButton(
      onPressed: onCancel,
      tooltip: 'Cancel transfer',
      visualDensity: VisualDensity.compact,
      iconSize: 16,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      icon: Icon(Icons.close_rounded, color: style?.color),
    );

    if (msg.transferState == TransferState.canceled) {
      final label = Text(
        msg.outgoing && onRetry != null
            ? 'Cancelled · Tap to send again'
            : 'Cancelled',
        style: style,
      );
      return line([
        Icon(Icons.block, size: 14, color: style?.color),
        const SizedBox(width: Spacing.xs),
        if (msg.outgoing && onRetry != null)
          InkWell(onTap: onRetry, borderRadius: Radii.smallAll, child: label)
        else
          label,
      ]);
    }
    if (msg.transferState == TransferState.failed ||
        msg.delivery == DeliveryStatus.failed) {
      final label = Text(
        onRetry == null ? 'Failed' : 'Failed · Tap to retry',
        style: style?.copyWith(color: chat.failed, fontWeight: FontWeight.w600),
      );
      return line([
        Icon(Icons.error_outline, size: 14, color: chat.failed),
        const SizedBox(width: Spacing.xs),
        if (onRetry == null)
          label
        else
          InkWell(onTap: onRetry, borderRadius: Radii.smallAll, child: label),
      ]);
    }
    if (_transferring(msg)) {
      return line([
        Flexible(
          child: _TransferLine(msg: msg, style: style),
        ),
        if (onCancel != null) cancelButton(),
      ]);
    }
    if (msg.transferState == TransferState.paused) {
      final progress = msg.transferProgress;
      final percent = progress == null || progress <= 0
          ? ''
          : ' at ${(progress * 100).floor()}%';
      return line([
        Icon(Icons.pause_circle_outline, size: 14, color: style?.color),
        const SizedBox(width: Spacing.xs),
        Flexible(
          child: Text('Paused$percent · resumes when connected', style: style),
        ),
        if (onCancel != null) cancelButton(),
      ]);
    }
    if (!msg.outgoing) return line([time]);

    final (IconData icon, Color color, String label) = switch (msg.delivery) {
      DeliveryStatus.queued => (
        Icons.schedule,
        chat.tickSent,
        'Waiting for connection',
      ),
      DeliveryStatus.sending => (Icons.schedule, chat.tickSent, 'Sending'),
      DeliveryStatus.sent => (Icons.done, chat.tickSent, 'Sent'),
      DeliveryStatus.delivered => (Icons.done_all, chat.tickSent, 'Delivered'),
      DeliveryStatus.read => (Icons.done_all, chat.tickRead, 'Read'),
      _ => (Icons.done, chat.tickSent, 'Sent'),
    };
    return line([
      if (msg.delivery == DeliveryStatus.queued) ...[
        Text('Waiting for connection', style: style),
        const SizedBox(width: Spacing.xs),
      ] else ...[
        time,
        const SizedBox(width: Spacing.xs),
      ],
      Icon(icon, size: 15, color: color, semanticLabel: label),
    ]);
  }
}

/// "45% · 1.2 MB/s · 12 s left" for a running transfer.
class _TransferLine extends ConsumerWidget {
  const _TransferLine({required this.msg, required this.style});

  final MessageRow msg;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rate = ref.watch(transferRateProvider(msg.id)).value;
    final progress = msg.transferProgress;
    final parts = [
      if (progress != null) '${(progress * 100).floor()}%',
      if (rate != null)
        describeRate(rate)
      else
        msg.outgoing ? 'Sending' : 'Receiving',
    ];
    return Text(
      parts.join(' · '),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// A notice from the app inside a conversation (for example a changed
/// security key), centred and unlike a message bubble.
class SystemNotice extends StatelessWidget {
  const SystemNotice({super.key, required this.msg});

  final MessageRow msg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(
          vertical: Spacing.s,
          horizontal: Spacing.xl,
        ),
        padding: const EdgeInsets.symmetric(
          vertical: Spacing.s,
          horizontal: Spacing.m,
        ),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: Radii.mediumAll,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.shield_outlined,
              size: 18,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: Spacing.s),
            Flexible(
              child: Text(
                msg.body,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chip between days in a conversation: "Today", "Yesterday", ...
class DaySeparator extends StatelessWidget {
  const DaySeparator({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: Spacing.m),
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.m,
          vertical: Spacing.xs,
        ),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: Radii.mediumAll,
        ),
        child: Text(
          formatDaySeparator(day),
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
