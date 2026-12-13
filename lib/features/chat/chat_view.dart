import 'dart:async';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/start_call.dart';
import 'package:airchat/features/chat/open_attachment.dart';
import 'package:airchat/features/chat/widgets/chat_dialogs.dart';
import 'package:airchat/features/chat/widgets/composer.dart';
import 'package:airchat/features/chat/widgets/contact_info.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/chat/widgets/security_code_dialog.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One conversation: header, messages and composer.
///
/// The same widget is a full page on phones ([ChatScreen]) and the detail
/// pane of the home screen on wider windows.
class ChatView extends ConsumerStatefulWidget {
  const ChatView({
    super.key,
    required this.peerId,
    this.onToggleInfo,
    this.infoOpen = false,
  });

  final String peerId;

  /// When set, the info button calls this (the home screen shows contact
  /// info in a side panel); otherwise it opens a drawer.
  final VoidCallback? onToggleInfo;

  /// Whether the side panel from [onToggleInfo] is showing.
  final bool infoOpen;

  @override
  ConsumerState<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends ConsumerState<ChatView> {
  static const _pageSize = 100;

  final _scroll = ScrollController();
  final _scaffold = GlobalKey<ScaffoldState>();

  /// Selected messages by id.
  final _selected = <String, MessageRow>{};
  bool get _selecting => _selected.isNotEmpty;

  /// How many of the newest messages are loaded; grows while scrolling back.
  int _limit = _pageSize;

  // Read once: ref can't be used in dispose().
  late final ConnectionStateProvider _conn = ref.read(connectionStateProvider);

  String get _peerId => widget.peerId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _opened();
  }

  @override
  void didUpdateWidget(ChatView old) {
    super.didUpdateWidget(old);
    if (old.peerId != widget.peerId) {
      _selected.clear();
      _limit = _pageSize;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _opened();
    }
  }

  /// Marks the chat read and tells notifications it's on screen.
  void _opened() {
    unawaited(ref.read(chatServiceProvider).markRead(_peerId));
    _conn.setInChatUserId(_peerId);
  }

  @override
  void dispose() {
    if (_conn.inChatUserId == _peerId) _conn.setInChatUserId(null);
    _scroll.dispose();
    super.dispose();
  }

  /// The list is reversed (newest at offset 0), so reaching the max extent
  /// means the oldest loaded message is visible.
  void _onScroll() {
    final pos = _scroll.position;
    if (pos.pixels < pos.maxScrollExtent - 200) return;
    final loaded =
        ref
            .read(conversationProvider((peerId: _peerId, limit: _limit)))
            .value
            ?.length ??
        0;
    if (loaded >= _limit) setState(() => _limit += _pageSize);
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    unawaited(
      _scroll.animateTo(0, duration: Durations.medium2, curve: Curves.easeOut),
    );
  }

  void _toggle(MessageRow msg) => setState(() {
    if (_selected.remove(msg.id) == null) _selected[msg.id] = msg;
  });

  Future<void> _copySelected() async {
    final text = [
      for (final m
          in _selected.values.toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt)))
        if (m.kind == MessageKind.text) m.body,
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(_selected.clear);
    SnackbarUtil.show(context, message: 'Copied');
  }

  Future<void> _deleteSelected() async {
    final rows = _selected.values.toList();
    final answer = await confirmDeleteMessages(
      context,
      count: rows.length,
      hasMedia: rows.any((m) => m.filePath != null),
    );
    if (answer == null || !mounted) return;
    setState(_selected.clear);
    await ref.read(chatServiceProvider).deleteMessages(_peerId, [
      for (final m in rows) m.id,
    ], deleteMedia: answer.deleteMedia);
  }

  Future<void> _clearChat() async {
    final answer = await confirmClearChat(context);
    if (answer == null || !mounted) return;
    await ref
        .read(chatServiceProvider)
        .clearConversation(_peerId, deleteMedia: answer.deleteMedia);
  }

  void _showInfo() {
    if (widget.onToggleInfo case final toggle?) {
      toggle();
    } else {
      _scaffold.currentState?.openEndDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionStateProvider);
    final peer = ref.watch(peerProvider(_peerId)).value;
    final name = peer?.displayName ?? conn.discovered[_peerId] ?? 'Unknown';
    final presence = conn.presenceOf(_peerId);
    final messages =
        ref
            .watch(conversationProvider((peerId: _peerId, limit: _limit)))
            .value ??
        const <MessageRow>[];

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(_selected.clear);
      },
      child: Scaffold(
        key: _scaffold,
        appBar: _selecting
            ? _selectionBar()
            : _header(name: name, presence: presence, peer: peer),
        endDrawer: widget.onToggleInfo == null
            ? Drawer(
                width: 360,
                child: SafeArea(child: ContactInfo(peerId: _peerId)),
              )
            : null,
        body: Column(
          children: [
            Expanded(
              child: messages.isEmpty
                  ? _EmptyChat(name: name)
                  : _MessageList(
                      messages: messages,
                      controller: _scroll,
                      selected: _selected,
                      onTap: (msg) => _selecting
                          ? _toggle(msg)
                          : openAttachment(context, msg, messages),
                      onLongPress: _toggle,
                      onRetry: (msg) =>
                          ref.read(chatServiceProvider).retry(_peerId, msg.id),
                    ),
            ),
            Composer(peerId: _peerId, onSent: _scrollToBottom),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _selectionBar() {
    final onlyText = _selected.values.every((m) => m.kind == MessageKind.text);
    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close),
        onPressed: () => setState(_selected.clear),
      ),
      title: Text('${_selected.length} selected'),
      actions: [
        if (onlyText)
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy_outlined),
            onPressed: _copySelected,
          ),
        IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline),
          onPressed: _deleteSelected,
        ),
      ],
    );
  }

  PreferredSizeWidget _header({
    required String name,
    required Presence presence,
    required PeerRow? peer,
  }) {
    final theme = Theme.of(context);
    final status = presence == Presence.offline && peer != null
        ? formatLastSeen(peer.lastSeenAt)
        : presence.label;
    return AppBar(
      titleSpacing: 0,
      title: InkWell(
        onTap: _showInfo,
        borderRadius: Radii.mediumAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s,
            vertical: Spacing.xs,
          ),
          child: Row(
            children: [
              PeerAvatar(name: name, presence: presence, radius: 18),
              const SizedBox(width: Spacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        IconButton(
          tooltip: presence == Presence.connected
              ? 'Voice call'
              : 'Voice call (not connected)',
          icon: const Icon(Icons.call_outlined),
          onPressed: () =>
              startCall(context, ref, CallPeer(id: _peerId, name: name)),
        ),
        IconButton(
          tooltip: 'Contact info',
          isSelected: widget.infoOpen,
          icon: const Icon(Icons.info_outline),
          selectedIcon: const Icon(Icons.info),
          onPressed: _showInfo,
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (value) => switch (value) {
            'security' => showSecurityCodeDialog(
              context,
              peerId: _peerId,
              name: name,
            ),
            'clear' => _clearChat(),
            _ => null,
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'security', child: Text('Security code')),
            PopupMenuItem(value: 'clear', child: Text('Clear chat')),
          ],
        ),
      ],
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.messages,
    required this.controller,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onRetry,
  });

  /// Newest first.
  final List<MessageRow> messages;
  final ScrollController controller;
  final Map<String, MessageRow> selected;
  final void Function(MessageRow) onTap;
  final void Function(MessageRow) onLongPress;
  final void Function(MessageRow) onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: Spacing.m),
      itemCount: messages.length,
      itemBuilder: (context, i) {
        final msg = messages[i];
        final older = i + 1 < messages.length ? messages[i + 1] : null;
        final Widget item = msg.kind == MessageKind.system
            ? SystemNotice(msg: msg)
            : MessageBubble(
                msg: msg,
                selected: selected.containsKey(msg.id),
                onTap: () => onTap(msg),
                onLongPress: () => onLongPress(msg),
                onRetry: msg.outgoing ? () => onRetry(msg) : null,
              );
        // Reversed list: a widget above the item comes before it in time.
        if (older != null && isSameDay(older.createdAt, msg.createdAt)) {
          return KeyedSubtree(key: ValueKey(msg.id), child: item);
        }
        return Column(
          key: ValueKey(msg.id),
          children: [
            DaySeparator(day: msg.createdAt),
            item,
          ],
        );
      },
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: Spacing.m),
            Text('Say hi to $name', style: theme.textTheme.titleMedium),
            const SizedBox(height: Spacing.xs),
            Text(
              'Messages are end-to-end encrypted and never leave your '
              'local network.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
