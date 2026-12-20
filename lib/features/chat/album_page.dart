import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/albums.dart';
import 'package:airchat/features/chat/open_attachment.dart';
import 'package:airchat/features/chat/reaction_usage.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:airchat/features/chat/widgets/album_bubble.dart';
import 'package:airchat/features/chat/widgets/bubble_meta.dart';
import 'package:airchat/features/chat/widgets/chat_dialogs.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/emoji/emoji_panel.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shows every photo and video of an album, one under the other at full
/// width, like WhatsApp: a page on phones, a dialog on desktop. Opened
/// from the album's "+N" tile.
///
/// [ids] are the album's messages when it was opened; the page follows
/// the album live from the chat's loaded messages ([limit], the chat's
/// own query), so transfers, reactions, deletions and photos still
/// arriving show up.
///
/// Completes with the message to reply to, when Reply was chosen.
Future<MessageRow?> showAlbum(
  BuildContext context, {
  required String peerId,
  required List<String> ids,
  required int limit,
}) {
  final page = AlbumPage(peerId: peerId, ids: ids, limit: limit);
  if (isDesktop) {
    return showDialog<MessageRow>(
      context: context,
      builder: (context) {
        final size = MediaQuery.sizeOf(context);
        return Dialog(
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 640,
              maxHeight: size.height * 0.9,
            ),
            child: page,
          ),
        );
      },
    );
  }
  return Navigator.of(
    context,
  ).push<MessageRow>(MaterialPageRoute(builder: (_) => page));
}

/// The list behind [showAlbum].
class AlbumPage extends ConsumerStatefulWidget {
  const AlbumPage({
    super.key,
    required this.peerId,
    required this.ids,
    required this.limit,
  });

  final String peerId;
  final List<String> ids;
  final int limit;

  @override
  ConsumerState<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends ConsumerState<AlbumPage> {
  /// Every message seen in the album so far, to find it again as it
  /// changes (its oldest photo may be deleted).
  late final _known = {...widget.ids};

  /// Selected messages by id.
  final _selected = <String, MessageRow>{};
  bool get _selecting => _selected.isNotEmpty;

  String get _peerId => widget.peerId;

  /// The album as it is now, oldest first: the chat's album holding one
  /// of [_known], or what is left of it once it's too small to be one.
  List<MessageRow> _itemsOf(List<MessageRow> messages) {
    for (final e in groupIntoEntries(messages)) {
      if (e is AlbumEntry && e.items.any((m) => _known.contains(m.id))) {
        _known.addAll(e.items.map((m) => m.id));
        return e.items;
      }
    }
    return [
      for (final m in messages.reversed)
        if (_known.contains(m.id) && m.deletedAt == null) m,
    ];
  }

  void _toggle(MessageRow m) => setState(() {
    if (_selected.remove(m.id) == null) _selected[m.id] = m;
  });

  Future<void> _react(MessageRow m, String emoji) async {
    setState(_selected.clear);
    if (emoji.isNotEmpty) {
      ref.read(reactionUsageProvider.notifier).record(emoji);
    }
    await ref
        .read(chatServiceProvider)
        .react(_peerId, m.id, emoji.isEmpty ? null : emoji);
  }

  Future<void> _pickReaction(MessageRow m, BuildContext anchor) async {
    final emoji = await pickEmoji(context, anchor: anchor);
    if (emoji == null || !mounted) return;
    await _react(m, emoji == m.myReaction ? '' : emoji);
  }

  Future<void> _forward() async {
    final ids = [for (final m in _selected.values) m.id];
    final targets = await pickForwardTargets(context);
    if (targets == null || !mounted) return;
    setState(_selected.clear);
    await ref.read(chatServiceProvider).forward(_peerId, ids, targets);
    if (mounted) {
      SnackbarUtil.show(
        context,
        message: targets.length == 1
            ? 'Forwarded'
            : 'Forwarded to ${targets.length} chats',
      );
    }
  }

  Future<void> _delete() async {
    final rows = _selected.values.toList();
    final answer = await confirmDeleteMessages(
      context,
      count: rows.length,
      hasMedia: rows.any((m) => m.filePath != null),
      canDeleteForEveryone: rows.every(
        (m) => m.outgoing && m.deletedAt == null,
      ),
    );
    if (answer == null || !mounted) return;
    setState(_selected.clear);
    final chat = ref.read(chatServiceProvider);
    final ids = [for (final m in rows) m.id];
    if (answer.forEveryone) {
      await chat.deleteForEveryone(_peerId, ids);
    } else {
      await chat.deleteMessages(_peerId, ids, deleteMedia: answer.deleteMedia);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages =
        ref
            .watch(conversationProvider((peerId: _peerId, limit: widget.limit)))
            .value ??
        const <MessageRow>[];
    final items = _itemsOf(messages);
    // Drop selections that were deleted meanwhile.
    _selected.removeWhere((id, _) => !items.any((m) => m.id == id));
    if (messages.isNotEmpty && items.isEmpty) {
      // Everything was deleted: nothing left to show.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }

    final peer = ref.watch(peerProvider(_peerId)).value;
    final name =
        peer?.displayName ??
        ref.watch(connectionStateProvider).discovered[_peerId] ??
        'Unknown';

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(_selected.clear);
      },
      child: Scaffold(
        appBar: _selecting
            ? _selectionBar()
            : AppBar(
                leading: isDesktop
                    ? IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).maybePop(),
                      )
                    : null,
                title: _Title(
                  sender: items.isNotEmpty && items.first.outgoing
                      ? 'You'
                      : name,
                  items: items,
                ),
              ),
        body: ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final m = items[i];
            return _Item(
              key: ValueKey(m.id),
              msg: m,
              selected: _selected.containsKey(m.id),
              onTap: () =>
                  _selecting ? _toggle(m) : openAttachment(context, m, items),
              onLongPress: () => _toggle(m),
              onRetry: m.outgoing
                  ? () => ref.read(chatServiceProvider).retry(_peerId, m.id)
                  : null,
              onCancel: () =>
                  ref.read(chatServiceProvider).cancelTransfer(_peerId, m.id),
              onReactionTap: (emoji) =>
                  _react(m, emoji == m.myReaction ? '' : emoji),
            );
          },
        ),
      ),
    );
  }

  PreferredSizeWidget _selectionBar() {
    final rows = _selected.values.toList();
    final single = rows.length == 1 ? rows.single : null;
    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close),
        onPressed: () => setState(_selected.clear),
      ),
      title: Text('${_selected.length}'),
      actions: [
        if (single != null) ...[
          IconButton(
            tooltip: 'Reply',
            icon: const Icon(Icons.reply),
            // Answered in the chat: back there, with the quote in the
            // composer.
            onPressed: () => Navigator.of(context).pop(single),
          ),
          Builder(
            builder: (anchor) => IconButton(
              tooltip: 'React',
              icon: const Icon(Icons.add_reaction_outlined),
              onPressed: () => _pickReaction(single, anchor),
            ),
          ),
        ],
        IconButton(
          tooltip: 'Forward',
          icon: const Icon(Icons.shortcut),
          onPressed: _forward,
        ),
        IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline),
          onPressed: _delete,
        ),
      ],
    );
  }
}

/// "Bob" over "9 photos, 3 videos · Today, 3:42 PM".
class _Title extends StatelessWidget {
  const _Title({required this.sender, required this.items});

  final String sender;
  final List<MessageRow> items;

  @override
  Widget build(BuildContext context) {
    final videos = items.where((m) => m.kind == MessageKind.video).length;
    final photos = items.length - videos;
    final counts = [
      if (photos > 0) '$photos ${photos == 1 ? 'photo' : 'photos'}',
      if (videos > 0) '$videos ${videos == 1 ? 'video' : 'videos'}',
    ].join(', ');
    final when = items.isEmpty
        ? null
        : '${formatDaySeparator(items.last.createdAt)}, '
              '${formatClock(items.last.createdAt)}';
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          [counts, ?when].where((s) => s.isNotEmpty).join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// One photo or video of the list: full width at its own shape, its time
/// and ticks in the corner, any problem and its reactions under it.
class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.msg,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onCancel,
    required this.onReactionTap,
    this.onRetry,
  });

  final MessageRow msg;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback? onRetry;
  final VoidCallback onCancel;
  final ValueChanged<String> onReactionTap;

  @override
  Widget build(BuildContext context) {
    final hasReaction = msg.myReaction != null || msg.theirReaction != null;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s,
        vertical: Spacing.xs,
      ),
      child: Column(
        crossAxisAlignment: msg.outgoing
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final dpr = MediaQuery.devicePixelRatioOf(context);
              return ClipRRect(
                borderRadius: Radii.mediumAll,
                child: Stack(
                  children: [
                    AlbumTile(
                      msg: msg,
                      selected: selected,
                      fill: false,
                      decodeWidth: (constraints.maxWidth * dpr).round(),
                      onTap: onTap,
                      onLongPress: onLongPress,
                    ),
                    PositionedDirectional(
                      end: Spacing.s,
                      bottom: Spacing.s,
                      child: IgnorePointer(
                        child: BubbleMeta(
                          msg: msg,
                          placement: MetaPlacement.overlay,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          MessageStatusLine(
            msg: msg,
            timeInBubble: true,
            onRetry: onRetry,
            onCancel: onCancel,
          ),
          if (hasReaction) ReactionChips(msg: msg, onTap: onReactionTap),
        ],
      ),
    );
  }
}
