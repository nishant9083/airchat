import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/home/widgets/empty_state.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The chats whose name contains [query] (all for an empty query).
List<ChatSummary> filterChats(List<ChatSummary> all, String query) {
  final q = query.trim().toLowerCase();
  return q.isEmpty
      ? all
      : [
          for (final c in all)
            if (c.peer.displayName.toLowerCase().contains(q)) c,
        ];
}

/// Conversations: pinned ones first, then the most recent.
///
/// Long-press (or right-click) selects a chat; while any are selected, taps
/// select more instead of opening. The actions for the selection are in
/// the home screen's top bar.
class ChatList extends ConsumerWidget {
  const ChatList({
    super.key,
    required this.query,
    required this.onOpen,
    required this.onFindDevices,
    this.selectedPeerId,
    this.selection = const {},
    this.onSelect,
  });

  /// Filters by name; empty shows all.
  final String query;
  final void Function(String peerId) onOpen;

  /// Chats selected for actions.
  final Set<String> selection;

  /// Selects or unselects a chat.
  final void Function(String peerId)? onSelect;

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
        final shown = filterChats(all, query);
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
          itemBuilder: (context, i) {
            final id = shown[i].peer.id;
            return ChatTile(
              key: ValueKey(id),
              summary: shown[i],
              presence: conn.presenceOf(id),
              selected: id == selectedPeerId,
              checked: selection.contains(id),
              onTap: selection.isNotEmpty && onSelect != null
                  ? () => onSelect!(id)
                  : () => onOpen(id),
              onSelect: onSelect == null ? null : () => onSelect!(id),
            );
          },
        );
      },
    );
  }
}

/// One conversation in [ChatList]. Long-press or right-click selects it.
class ChatTile extends StatelessWidget {
  const ChatTile({
    super.key,
    required this.summary,
    required this.presence,
    required this.onTap,
    this.selected = false,
    this.checked = false,
    this.onSelect,
  });

  final ChatSummary summary;
  final Presence presence;
  final VoidCallback onTap;

  /// Open beside the list.
  final bool selected;

  /// Selected for actions: a tick on the avatar.
  final bool checked;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final last = summary.lastMessage;
    final unread = summary.unreadCount;
    final (icon, preview) = previewOf(last);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: unread > 0 ? scheme.onSurface : scheme.onSurfaceVariant,
      fontWeight: unread > 0 ? FontWeight.w600 : null,
    );

    final pinned = summary.peer.pinnedAt != null;
    return GestureDetector(
      onSecondaryTap: onSelect,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s),
        child: ListTile(
          selected: selected || checked,
          selectedTileColor: checked
              ? scheme.primaryContainer
              : scheme.secondaryContainer,
          selectedColor: checked
              ? scheme.onPrimaryContainer
              : scheme.onSecondaryContainer,
          shape: const RoundedRectangleBorder(borderRadius: Radii.largeAll),
          onTap: onTap,
          onLongPress: onSelect,
          leading: Stack(
            clipBehavior: Clip.none,
            children: [
              PeerAvatar(name: summary.peer.displayName, presence: presence),
              PositionedDirectional(
                end: -2,
                bottom: -2,
                child: AnimatedScale(
                  scale: checked ? 1 : 0,
                  duration: Durations.short3,
                  curve: Curves.easeOutBack,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.surface, width: 2),
                    ),
                    child: Icon(Icons.check, size: 14, color: scheme.onPrimary),
                  ),
                ),
              ),
            ],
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (pinned)
                    Padding(
                      padding: EdgeInsets.only(
                        right: unread > 0 ? Spacing.xs : 0,
                      ),
                      child: Icon(
                        Icons.push_pin,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                        semanticLabel: 'Pinned',
                      ),
                    ),
                  if (unread > 0)
                    Badge(
                      label: Text(unread > 99 ? '99+' : '$unread'),
                      backgroundColor: scheme.primary,
                      textColor: scheme.onPrimary,
                    )
                  else if (!pinned)
                    const SizedBox(height: 16),
                ],
              ),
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
