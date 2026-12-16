import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/features/chat/widgets/chat_dialogs.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/home/widgets/empty_state.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Conversations, most recent first.
class ChatList extends ConsumerWidget {
  const ChatList({
    super.key,
    required this.query,
    required this.onOpen,
    required this.onFindDevices,
    this.selectedPeerId,
  });

  /// Filters by name; empty shows all.
  final String query;
  final void Function(String peerId) onOpen;

  /// Switches to the Nearby tab (from the empty state).
  final VoidCallback onFindDevices;

  /// Highlighted when the chat is open beside the list.
  final String? selectedPeerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chats = ref.watch(chatListProvider);
    final conn = ref.watch(connectionStateProvider);
    return chats.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load chats',
        message: '$e',
      ),
      data: (all) {
        final q = query.trim().toLowerCase();
        final shown = q.isEmpty
            ? all
            : [
                for (final c in all)
                  if (c.peer.displayName.toLowerCase().contains(q)) c,
              ];
        if (all.isEmpty) {
          return EmptyState(
            icon: Icons.forum_outlined,
            title: 'No chats yet',
            message:
                'Devices running AirChat on the same network show up under '
                'Nearby. Open one to start chatting.',
            action: FilledButton.tonalIcon(
              onPressed: onFindDevices,
              icon: const Icon(Icons.wifi_tethering),
              label: const Text('Find devices'),
            ),
          );
        }
        if (shown.isEmpty) {
          return EmptyState(
            icon: Icons.search_off,
            title: 'No matches',
            message: 'No chat matches "$query".',
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s),
          itemCount: shown.length,
          itemBuilder: (context, i) => ChatTile(
            key: ValueKey(shown[i].peer.id),
            summary: shown[i],
            presence: conn.presenceOf(shown[i].peer.id),
            selected: shown[i].peer.id == selectedPeerId,
            onTap: () => onOpen(shown[i].peer.id),
          ),
        );
      },
    );
  }
}

/// One conversation in [ChatList]. Long-press or right-click for actions.
class ChatTile extends ConsumerWidget {
  const ChatTile({
    super.key,
    required this.summary,
    required this.presence,
    required this.onTap,
    this.selected = false,
  });

  final ChatSummary summary;
  final Presence presence;
  final VoidCallback onTap;
  final bool selected;

  Future<void> _menu(BuildContext context, WidgetRef ref, Offset at) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: const [PopupMenuItem(value: 'delete', child: Text('Delete chat'))],
    );
    if (choice != 'delete' || !context.mounted) return;
    final answer = await confirmDeleteChat(
      context,
      name: summary.peer.displayName,
    );
    if (answer == null) return;
    await ref
        .read(chatServiceProvider)
        .deleteChat(summary.peer.id, deleteMedia: answer.deleteMedia);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final last = summary.lastMessage;
    final unread = summary.unreadCount;
    final (icon, preview) = previewOf(last);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: unread > 0 ? scheme.onSurface : scheme.onSurfaceVariant,
      fontWeight: unread > 0 ? FontWeight.w600 : null,
    );

    return GestureDetector(
      onLongPressStart: (d) => _menu(context, ref, d.globalPosition),
      onSecondaryTapUp: (d) => _menu(context, ref, d.globalPosition),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s),
        child: ListTile(
          selected: selected,
          selectedTileColor: scheme.secondaryContainer,
          selectedColor: scheme.onSecondaryContainer,
          shape: const RoundedRectangleBorder(borderRadius: Radii.largeAll),
          onTap: onTap,
          leading: PeerAvatar(
            name: summary.peer.displayName,
            presence: presence,
          ),
          title: Text(
            summary.peer.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Row(
            children: [
              if (last != null &&
                  last.outgoing &&
                  last.kind != MessageKind.call)
                Padding(
                  padding: const EdgeInsets.only(right: Spacing.xs),
                  child: Text('You:', style: muted),
                ),
              if (icon != null)
                Padding(
                  padding: const EdgeInsets.only(right: Spacing.xs),
                  child: Icon(icon, size: 16, color: muted?.color),
                ),
              Expanded(
                child: Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
            ],
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (last != null)
                Text(
                  formatListTime(last.createdAt),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: unread > 0
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: Spacing.xs),
              if (unread > 0)
                Badge(
                  label: Text(unread > 99 ? '99+' : '$unread'),
                  backgroundColor: scheme.primary,
                  textColor: scheme.onPrimary,
                )
              else
                const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// The icon and one-line text shown for the last message of a chat.
(IconData?, String) previewOf(MessageRow? msg) => switch (msg) {
  null => (null, 'No messages yet'),
  MessageRow(deletedAt: _?) => (Icons.block, 'This message was deleted'),
  MessageRow(kind: MessageKind.text) => (null, msg.body),
  MessageRow(kind: MessageKind.image) =>
    isGif(msg)
        ? (Icons.gif_box_outlined, 'GIF')
        : (Icons.image_outlined, 'Photo'),
  MessageRow(kind: MessageKind.video) => (Icons.videocam_outlined, 'Video'),
  MessageRow(kind: MessageKind.sticker) => (
    Icons.sticky_note_2_outlined,
    'Sticker',
  ),
  MessageRow(kind: MessageKind.audio) => (Icons.mic_none, 'Audio'),
  MessageRow(kind: MessageKind.file) => (
    Icons.insert_drive_file_outlined,
    msg.fileName ?? 'File',
  ),
  MessageRow(kind: MessageKind.call) => (
    Icons.call_outlined,
    msg.callDuration == null || msg.callDuration!.isEmpty
        ? (msg.outgoing ? 'Call not answered' : 'Missed call')
        : 'Call · ${msg.callDuration}',
  ),
  MessageRow(kind: MessageKind.system) => (null, msg.body),
};
