import 'dart:async';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/providers/wallpaper_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/chat_wallpaper.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/start_call.dart';
import 'package:airchat/features/chat/album_page.dart';
import 'package:airchat/features/chat/albums.dart';
import 'package:airchat/features/chat/open_attachment.dart';
import 'package:airchat/features/chat/reaction_usage.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:airchat/features/chat/typing.dart';
import 'package:airchat/features/chat/widgets/album_bubble.dart';
import 'package:airchat/features/chat/widgets/bubble_shape.dart';
import 'package:airchat/features/chat/widgets/chat_dialogs.dart';
import 'package:airchat/features/chat/widgets/composer.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/chat/widgets/reaction_bar.dart';
import 'package:airchat/features/chat/widgets/security_code_dialog.dart';
import 'package:airchat/features/chat/widgets/swipe_to_reply.dart';
import 'package:airchat/shared/emoji/emoji_panel.dart';
import 'package:airchat/shared/format/message_format.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/voice_playback.dart';
import 'package:airchat/shared/widgets/empty_state.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/shared/widgets/typing_dots.dart';
import 'package:desktop_drop/desktop_drop.dart';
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

  /// Which messages are new since the list was last drawn, to animate them.
  final _arrivals = _Arrivals();

  /// Selected messages by id.
  final _selected = <String, MessageRow>{};
  bool get _selecting => _selected.isNotEmpty;

  /// How many of the newest messages are loaded; grows while scrolling back.
  int _limit = _pageSize;

  /// The message being answered or edited in the composer.
  MessageRow? _replyTo;
  MessageRow? _editing;

  /// In-chat search: null when not searching.
  String? _query;

  /// Files are being dragged over the chat (desktop).
  bool _dragging = false;
  List<MessageRow> _results = const [];
  Timer? _searchDebounce;
  final _searchText = TextEditingController();

  /// A message briefly highlighted after jumping to it.
  String? _highlight;
  final _highlightKey = GlobalKey();

  /// The long-pressed message the quick-reaction bar floats over, while it
  /// is the only one selected.
  String? _reactionTarget;
  final _reactionLink = LayerLink();
  final _reactionAnchor = _AnchorSlot();
  final _listArea = GlobalKey();

  /// Whether the bar fits above its message; otherwise it goes below.
  bool _barAbove = true;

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
      _replyTo = null;
      _editing = null;
      _query = null;
      _highlight = null;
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
    _searchDebounce?.cancel();
    _searchText.dispose();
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
    _reactionTarget = null;
    if (_selected.remove(msg.id) == null) _selected[msg.id] = msg;
  });

  /// Selects all of [msgs] (the photos under an album's "+N"), or
  /// unselects them when they all are already.
  void _toggleAll(List<MessageRow> msgs) => setState(() {
    _reactionTarget = null;
    if (msgs.every((m) => _selected.containsKey(m.id))) {
      for (final m in msgs) {
        _selected.remove(m.id);
      }
    } else {
      for (final m in msgs) {
        _selected[m.id] = m;
      }
    }
  });

  /// Opens the list of every photo in [album]; choosing Reply there
  /// comes back to answer it here.
  Future<void> _showAlbum(AlbumEntry album) async {
    final reply = await showAlbum(
      context,
      peerId: _peerId,
      ids: [for (final m in album.items) m.id],
      limit: _limit,
    );
    if (reply != null && mounted) _reply(reply);
  }

  /// A long press selects the message and, when it is the only one, shows
  /// the quick-reaction bar over it.
  void _longPress(MessageRow msg) {
    _toggle(msg);
    if (_selected.length != 1 ||
        !_selected.containsKey(msg.id) ||
        !_isMessage(msg)) {
      return;
    }
    setState(() => _reactionTarget = msg.id);
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeBar());
  }

  /// Puts the bar below the message when there's no room above it.
  void _placeBar() {
    final anchor = _reactionAnchor.context?.findRenderObject();
    final area = _listArea.currentContext?.findRenderObject();
    if (!mounted || anchor is! RenderBox || area is! RenderBox) return;
    if (!anchor.attached || !area.attached) return;
    final top = anchor.localToGlobal(Offset.zero, ancestor: area).dy;
    final above = top > _ReactionBarPosition.room;
    if (above != _barAbove) setState(() => _barAbove = above);
  }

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
      canDeleteForEveryone: rows.every(_canDeleteForEveryone),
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

  static bool _canDeleteForEveryone(MessageRow m) =>
      m.outgoing &&
      m.deletedAt == null &&
      m.kind != MessageKind.call &&
      m.kind != MessageKind.system;

  static bool _isMessage(MessageRow m) =>
      m.deletedAt == null &&
      m.kind != MessageKind.call &&
      m.kind != MessageKind.system;

  void _reply(MessageRow m) => setState(() {
    _selected.clear();
    _editing = null;
    _replyTo = m;
  });

  void _edit(MessageRow m) => setState(() {
    _selected.clear();
    _replyTo = null;
    _editing = m;
  });

  /// Opens the full emoji picker to react to [m] (on desktop beside
  /// [anchor], the button that asked). Picking its current reaction again
  /// removes it.
  Future<void> _pickReaction(MessageRow m, BuildContext anchor) async {
    final emoji = await pickEmoji(context, anchor: anchor);
    if (emoji == null || !mounted) return;
    await _reactWith(m, emoji == m.myReaction ? '' : emoji);
  }

  /// Sets this user's reaction to [m]; `''` removes it.
  Future<void> _reactWith(MessageRow m, String emoji) async {
    setState(_selected.clear);
    if (emoji.isNotEmpty) {
      ref.read(reactionUsageProvider.notifier).record(emoji);
    }
    await ref
        .read(chatServiceProvider)
        .react(_peerId, m.id, emoji.isEmpty ? null : emoji);
  }

  /// A reaction chip under a bubble: tapping your own takes it back,
  /// tapping theirs reacts the same.
  Future<void> _onReactionChip(MessageRow m, String emoji) =>
      _reactWith(m, emoji == m.myReaction ? '' : emoji);

  Future<void> _forwardSelected() async {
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

  // ---------------------------------------------------------------------------
  // Search and jumping to a message
  // ---------------------------------------------------------------------------

  void _startSearch() => setState(() {
    _selected.clear();
    _searchText.clear();
    _query = '';
    _results = const [];
  });

  /// Empties the search field and keeps searching.
  void _clearQuery() {
    _searchText.clear();
    _onQuery('');
  }

  void _endSearch() => setState(() {
    _searchDebounce?.cancel();
    _query = null;
    _results = const [];
  });

  void _onQuery(String q) {
    setState(() => _query = q);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(Durations.medium1, () async {
      final text = q.trim();
      final results = text.isEmpty
          ? const <MessageRow>[]
          : await ref
                .read(messageRepositoryProvider)
                .search(text, peerId: _peerId);
      if (mounted && _query == q) setState(() => _results = results);
    });
  }

  /// Scrolls to message [id] (loading older messages if needed) and
  /// highlights it for a moment.
  Future<void> _jumpTo(String id) async {
    final repo = ref.read(messageRepositoryProvider);
    final target = await repo.find(_peerId, id);
    if (target == null || !mounted) return;
    final newer = await repo.countNewerThan(_peerId, target.createdAt);
    if (!mounted) return;
    setState(() {
      _query = null;
      _highlight = id;
      if (newer + 20 > _limit) _limit = newer + _pageSize;
    });
    // The list builds lazily: scroll towards older messages until the
    // target has been built, then bring it into view.
    for (var i = 0; i < 60 && mounted; i++) {
      await WidgetsBinding.instance.endOfFrame;
      final ctx = _highlightKey.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: Durations.medium2,
        );
        break;
      }
      if (!_scroll.hasClients) continue;
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent) continue; // still loading
      _scroll.jumpTo(
        (pos.pixels + pos.viewportDimension).clamp(0, pos.maxScrollExtent),
      );
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted && _highlight == id) setState(() => _highlight = null);
  }

  /// Tapping a call in the chat calls back the same way (voice or video).
  void _callBack(MessageRow call, String name) => startCall(
    context,
    ref,
    CallPeer(id: _peerId, name: name),
    video: call.callVideo,
  );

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
      context.openContactInfo(_peerId);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The chat owns voice-note playback, so a note keeps playing when its
    // bubble scrolls out of view; leaving the chat disposes it and stops it.
    ref.listen(voicePlaybackProvider(_peerId), (_, _) {});
    final conn = ref.watch(connectionStateProvider);
    final peer = ref.watch(peerProvider(_peerId)).value;
    final name = peer?.displayName ?? conn.discovered[_peerId] ?? 'Unknown';
    final presence = conn.presenceOf(_peerId);
    final messages =
        ref
            .watch(conversationProvider((peerId: _peerId, limit: _limit)))
            .value ??
        const <MessageRow>[];

    final searching = _query != null;
    Widget page = PopScope(
      canPop: !_selecting && !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selecting) {
          setState(_selected.clear);
        } else if (searching) {
          _endSearch();
        }
      },
      child: Scaffold(
        appBar: _selecting
            ? _selectionBar()
            : searching
            ? _searchBar()
            : _header(name: name, presence: presence, peer: peer),
        body: Column(
          children: [
            Expanded(
              child: searching && _query!.trim().isNotEmpty
                  ? _SearchResults(
                      query: _query!.trim(),
                      results: _results,
                      name: name,
                      onTap: (m) => _jumpTo(m.id),
                    )
                  : _WithWallpaper(
                      child: messages.isEmpty
                          ? _EmptyChat(name: name)
                          : Stack(
                              key: _listArea,
                              children: [
                                _MessageList(
                                  messages: messages,
                                  arrivals: _arrivals,
                                  controller: _scroll,
                                  selected: _selected,
                                  highlight: _highlight,
                                  highlightKey: _highlightKey,
                                  onTap: (msg) => _selecting
                                      ? _toggle(msg)
                                      : msg.kind == MessageKind.call
                                      ? _callBack(msg, name)
                                      : openAttachment(context, msg, messages),
                                  onLongPress: _longPress,
                                  selecting: _selecting,
                                  onShowAlbum: _showAlbum,
                                  onSelectAll: _toggleAll,
                                  onReactionTap: _onReactionChip,
                                  reactionTarget: _barTarget(messages)?.id,
                                  reactionLink: _reactionLink,
                                  reactionAnchor: _reactionAnchor,
                                  onRetry: (msg) => ref
                                      .read(chatServiceProvider)
                                      .retry(_peerId, msg.id),
                                  onCancel: (msg) => ref
                                      .read(chatServiceProvider)
                                      .cancelTransfer(_peerId, msg.id),
                                  onQuoteTap: _jumpTo,
                                  // Not while selecting: then a drag is just a drag.
                                  canReply: (msg) =>
                                      !_selecting && _isMessage(msg),
                                  onReply: _reply,
                                ),
                                if (_barTarget(messages) case final m?)
                                  _ReactionBarPosition(
                                    link: _reactionLink,
                                    outgoing: m.outgoing,
                                    above: _barAbove,
                                    child: ReactionBar(
                                      key: ValueKey(m.id),
                                      current: m.myReaction,
                                      onReact: (emoji) => _reactWith(m, emoji),
                                      onMore: (anchor) =>
                                          _pickReaction(m, anchor),
                                    ),
                                  ),
                              ],
                            ),
                    ),
            ),
            Composer(
              peerId: _peerId,
              onSent: _scrollToBottom,
              replyTo: _replyTo,
              editing: _editing,
              onCancel: () => setState(() {
                _replyTo = null;
                _editing = null;
              }),
            ),
          ],
        ),
      ),
    );
    if (isDesktop) {
      page = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (details) {
          setState(() => _dragging = false);
          unawaited(
            sendFilesWithConfirm(
              context,
              ref.read(chatServiceProvider),
              peerId: _peerId,
              name: name,
              paths: details.files.map((f) => f.path),
            ).then((_) => _scrollToBottom()),
          );
        },
        child: Stack(
          children: [
            page,
            if (_dragging) Positioned.fill(child: _DropOverlay(name: name)),
          ],
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {primaryShortcut(LogicalKeyboardKey.keyF): _startSearch},
      child: page,
    );
  }

  /// The message the quick-reaction bar is showing for, fresh from the
  /// database (so its current reaction is up to date), or null.
  MessageRow? _barTarget(List<MessageRow> messages) {
    final id = _reactionTarget;
    if (id == null || _selected.length != 1 || !_selected.containsKey(id)) {
      return null;
    }
    for (final m in messages) {
      if (m.id == id) return _isMessage(m) ? m : null;
    }
    return null;
  }

  PreferredSizeWidget _selectionBar() {
    final rows = _selected.values.toList();
    final single = rows.length == 1 ? rows.single : null;
    final onlyText = rows.every(
      (m) => m.kind == MessageKind.text && m.deletedAt == null,
    );
    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close),
        onPressed: () => setState(_selected.clear),
      ),
      title: Text('${_selected.length}'),
      actions: [
        if (single != null && _isMessage(single)) ...[
          IconButton(
            tooltip: 'Reply',
            icon: const Icon(Icons.reply),
            onPressed: () => _reply(single),
          ),
          Builder(
            builder: (anchor) => IconButton(
              tooltip: 'React',
              icon: const Icon(Icons.add_reaction_outlined),
              onPressed: () => _pickReaction(single, anchor),
            ),
          ),
        ],
        if (single != null &&
            single.outgoing &&
            single.kind == MessageKind.text &&
            single.deletedAt == null)
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _edit(single),
          ),
        if (onlyText)
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy_outlined),
            onPressed: _copySelected,
          ),
        if (rows.every(_isMessage))
          IconButton(
            tooltip: 'Forward',
            icon: const Icon(Icons.shortcut),
            onPressed: _forwardSelected,
          ),
        IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline),
          onPressed: _deleteSelected,
        ),
      ],
    );
  }

  PreferredSizeWidget _searchBar() => AppBar(
    leading: IconButton(
      tooltip: 'Close search',
      icon: const Icon(Icons.arrow_back),
      onPressed: _endSearch,
    ),
    title: TextField(
      controller: _searchText,
      autofocus: true,
      decoration: const InputDecoration(
        hintText: 'Search this chat',
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
      textInputAction: TextInputAction.search,
      onChanged: _onQuery,
    ),
    actions: [
      if (_query?.isNotEmpty ?? false)
        IconButton(
          tooltip: 'Clear search',
          icon: const Icon(Icons.close),
          onPressed: _clearQuery,
        ),
    ],
  );

  PreferredSizeWidget _header({
    required String name,
    required Presence presence,
    required PeerRow? peer,
  }) {
    final theme = Theme.of(context);
    final typing =
        presence == Presence.connected &&
        (ref.watch(typingProvider(_peerId)).value ?? false);
    final status = typing
        ? 'typing…'
        : ref
              .watch(connectionStateProvider)
              .statusOf(_peerId, lastSeenAt: peer?.lastSeenAt);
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
                    Semantics(
                      liveRegion: typing,
                      // Connected → typing → last seen: a quick crossfade.
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : Durations.short4,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [...previous, ?current],
                        ),
                        child: Row(
                          key: ValueKey(status),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                // The dots say the rest.
                                typing ? 'typing' : status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: typing
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (typing) ...[
                              const SizedBox(width: Spacing.xxs),
                              TypingDots(color: theme.colorScheme.primary),
                            ],
                          ],
                        ),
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
              ? 'Video call'
              : 'Video call (not connected)',
          icon: const Icon(Icons.videocam_outlined),
          onPressed: () => startCall(
            context,
            ref,
            CallPeer(id: _peerId, name: name),
            video: true,
          ),
        ),
        IconButton(
          tooltip: presence == Presence.connected
              ? 'Voice call'
              : 'Voice call (not connected)',
          icon: const Icon(Icons.call_outlined),
          onPressed: () =>
              startCall(context, ref, CallPeer(id: _peerId, name: name)),
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (value) => switch (value) {
            'info' => _showInfo(),
            'search' => _startSearch(),
            'security' => showSecurityCodeDialog(
              context,
              peerId: _peerId,
              name: name,
            ),
            'gallery' => context.openGallery(_peerId),
            'clear' => _clearChat(),
            _ => null,
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'info',
              child: Text(
                widget.infoOpen ? 'Hide contact info' : 'Contact info',
              ),
            ),
            const PopupMenuItem(value: 'search', child: Text('Search')),
            const PopupMenuItem(
              value: 'gallery',
              child: Text('Media and files'),
            ),
            const PopupMenuItem(
              value: 'security',
              child: Text('Security code'),
            ),
            const PopupMenuItem(value: 'clear', child: Text('Clear chat')),
          ],
        ),
      ],
    );
  }
}

/// Shown over the chat while files are dragged onto it.
class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: ColoredBox(
        color: scheme.primaryContainer.withValues(alpha: 0.85),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.file_upload_outlined,
                size: 56,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(height: Spacing.m),
              Text(
                'Drop to send to $name',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.messages,
    required this.arrivals,
    required this.controller,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onRetry,
    required this.onCancel,
    required this.onQuoteTap,
    required this.canReply,
    required this.onReply,
    required this.onReactionTap,
    required this.selecting,
    required this.onShowAlbum,
    required this.onSelectAll,
    required this.reactionLink,
    required this.reactionAnchor,
    this.reactionTarget,
    this.highlight,
    this.highlightKey,
  });

  /// Newest first.
  final List<MessageRow> messages;
  final _Arrivals arrivals;
  final ScrollController controller;
  final Map<String, MessageRow> selected;
  final void Function(MessageRow) onTap;
  final void Function(MessageRow) onLongPress;
  final void Function(MessageRow) onRetry;
  final void Function(MessageRow) onCancel;
  final void Function(String id) onQuoteTap;

  /// Whether [msg] can be swiped to reply to it.
  final bool Function(MessageRow msg) canReply;
  final void Function(MessageRow msg) onReply;

  /// A reaction chip under [msg] was tapped.
  final void Function(MessageRow msg, String emoji) onReactionTap;

  /// Messages are being selected.
  final bool selecting;

  /// An album's "+N" was tapped: show all of it.
  final void Function(AlbumEntry album) onShowAlbum;

  /// Select (or unselect) all of these at once.
  final void Function(List<MessageRow> msgs) onSelectAll;

  /// The message the quick-reaction bar floats over: its item leads
  /// [reactionLink] and fills [reactionAnchor].
  final String? reactionTarget;
  final LayerLink reactionLink;
  final _AnchorSlot reactionAnchor;

  /// A message to highlight, and the key to give it so it can be found.
  final String? highlight;
  final GlobalKey? highlightKey;

  @override
  Widget build(BuildContext context) {
    final entries = groupIntoEntries(messages);
    final marked = {...selected.keys, ?highlight};
    // Entries that weren't here last time are marked to animate in.
    arrivals.note(entries);
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: Spacing.m),
      itemCount: entries.length,
      // Keeps an item's state (a playing voice note, a swipe) when albums
      // form or new messages arrive.
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final i = entries.indexWhere((e) => e.newest.id == key.value);
        return i < 0 ? null : i;
      },
      itemBuilder: (context, i) {
        final entry = entries[i];
        final msg = entry.newest;
        final older = i + 1 < entries.length ? entries[i + 1].newest : null;
        final newer = i > 0 ? entries[i - 1].oldest : null;
        // Runs from the same side are drawn as a group: close together,
        // with a tail only on the last bubble.
        final position = (
          first: older == null || !sameBubbleGroup(older, entry.oldest),
          last: newer == null || !sameBubbleGroup(msg, newer),
        );
        final highlighted = highlight != null && entry.contains(highlight!);
        Widget item = switch (entry) {
          AlbumEntry() => AlbumBubble(
            album: entry,
            selected: marked,
            onTap: onTap,
            onLongPress: onLongPress,
            selecting: selecting,
            onShowAll: () => onShowAlbum(entry),
            onSelectAll: onSelectAll,
            onRetry: entry.outgoing ? (msgs) => msgs.forEach(onRetry) : null,
            onCancel: (msgs) => msgs.forEach(onCancel),
            onReactionTap: onReactionTap,
            position: position,
          ),
          SingleEntry() when msg.kind == MessageKind.system => SystemNotice(
            msg: msg,
          ),
          SingleEntry() => MessageBubble(
            msg: msg,
            selected: selected.containsKey(msg.id) || highlighted,
            selecting: selecting,
            onTap: () => onTap(msg),
            onLongPress: () => onLongPress(msg),
            onRetry: msg.outgoing ? () => onRetry(msg) : null,
            onCancel: () => onCancel(msg),
            onQuoteTap: onQuoteTap,
            onReactionTap: (emoji) => onReactionTap(msg, emoji),
            position: position,
          ),
        };
        // Every item has a target, so the tree keeps its shape (and state)
        // when the bar moves; only the bar's message has the shared link.
        final anchored =
            reactionTarget != null && entry.contains(reactionTarget!);
        item = CompositedTransformTarget(
          link: anchored ? reactionLink : LayerLink(),
          child: _AnchorProbe(
            slot: anchored ? reactionAnchor : null,
            child: item,
          ),
        );
        if (msg.kind != MessageKind.system) {
          // An album is answered as its newest photo.
          item = SwipeToReply(
            enabled: canReply(msg),
            onReply: () => onReply(msg),
            child: item,
          );
        }
        if (highlighted) item = KeyedSubtree(key: highlightKey, child: item);
        // Reversed list: a widget above the item comes before it in time.
        if (older != null &&
            isSameDay(older.createdAt, entry.oldest.createdAt)) {
          return _ArrivingMessage(
            key: ValueKey(msg.id),
            arrivals: arrivals,
            outgoing: msg.outgoing,
            child: item,
          );
        }
        final withDay = Column(
          // Stretch, or the bubble shrinks to its own width and the
          // Column centres it: the first message of every day sat in the
          // middle instead of at its side.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DaySeparator(day: entry.oldest.createdAt),
            item,
          ],
        );
        return _ArrivingMessage(
          key: ValueKey(msg.id),
          arrivals: arrivals,
          outgoing: msg.outgoing,
          child: withDay,
        );
      },
    );
  }
}

/// Tells which messages arrived while the chat was open: those that show
/// up below the newest one the list had drawn. Messages loaded further back
/// (scrolling up) and the first look at a chat don't count.
///
/// An arrival stays marked until its item takes it ([take]): the list can
/// be rebuilt again (marking it read) before the item is first built.
class _Arrivals {
  String? _newest;
  final _fresh = <String>{};

  /// Marks the entries of [entries] (newest first) that are new since the
  /// last call.
  void note(List<ChatEntry> entries) {
    if (entries.isEmpty) return;
    final previous = _newest;
    _newest = entries.first.newest.id;
    if (previous == null) return;
    final at = entries.indexWhere((e) => e.contains(previous));
    // Not found: the chat changed or the message was deleted. Animate
    // nothing rather than everything.
    for (final e in entries.take(at < 0 ? 0 : at)) {
      _fresh.add(e.newest.id);
    }
  }

  /// Whether the entry keyed [id] just arrived; only true once.
  bool take(String id) => _fresh.remove(id);
}

/// A message that just arrived: it opens up room at the bottom of the
/// chat, so the older ones glide up, and rises and fades in from its side.
/// Shown at once when it didn't just arrive, and when the system asks for
/// reduced motion.
class _ArrivingMessage extends StatefulWidget {
  const _ArrivingMessage({
    required ValueKey<String> super.key,
    required this.arrivals,
    required this.outgoing,
    required this.child,
  });

  final _Arrivals arrivals;
  final bool outgoing;
  final Widget child;

  @override
  State<_ArrivingMessage> createState() => _ArrivingMessageState();
}

class _ArrivingMessageState extends State<_ArrivingMessage>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  late final Animation<double> _curve;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only decided once, when the message first appears.
    if (_decided) return;
    _decided = true;
    final id = (widget.key! as ValueKey<String>).value;
    if (!widget.arrivals.take(id) || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final controller = AnimationController(
      vsync: this,
      duration: Durations.medium2,
    );
    _controller = controller;
    _curve = CurvedAnimation(parent: controller, curve: Curves.easeOutCubic);
    controller
      ..forward()
      ..addStatusListener((status) {
        // Done: drop the transitions so the message is an ordinary item.
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _done = true);
        }
      });
  }

  bool _decided = false;
  bool _done = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || _done) return widget.child;
    final slide = Tween<Offset>(
      begin: Offset(widget.outgoing ? 0.04 : -0.04, 0.35),
      end: Offset.zero,
    ).animate(_curve);
    return SizeTransition(
      sizeFactor: _curve,
      alignment: Alignment.topCenter,
      // SizeTransition aligns its child with loose constraints: the row
      // would shrink to the bubble and sit in the middle until the
      // animation ends, then jump to its side. Keep it full width.
      child: SizedBox(
        width: double.infinity,
        child: FadeTransition(
          opacity: _curve,
          child: SlideTransition(position: slide, child: widget.child),
        ),
      ),
    );
  }
}

/// The chat background the user chose, behind [child].
class _WithWallpaper extends ConsumerWidget {
  const _WithWallpaper({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallpaper = ref.watch(chatWallpaperProvider);
    return Stack(
      children: [
        Positioned.fill(
          child: ChatWallpaperView(
            id: wallpaper.id,
            photoPath: wallpaper.photoPath,
          ),
        ),
        Positioned.fill(
          child: ChatWallpaperColors(id: wallpaper.id, child: child),
        ),
      ],
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // On a card, so it reads on any chat background.
    return Center(
      child: Card(
        margin: const EdgeInsets.all(Spacing.xl),
        color: theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.92),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EmptyIcon(icon: Icons.lock_outline_rounded, size: 80),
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
      ),
    );
  }
}

/// Messages matching an in-chat search, newest first.
class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.query,
    required this.results,
    required this.name,
    required this.onTap,
  });

  final String query;
  final List<MessageRow> results;
  final String name;
  final void Function(MessageRow) onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (results.isEmpty) {
      return Center(
        child: Text(
          'No messages with "$query"',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, i) {
        final m = results[i];
        return ListTile(
          title: Text(m.outgoing ? 'You' : name),
          subtitle: Text.rich(
            _highlightMatch(plainMessage(m.body), query, theme),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            formatListTime(m.createdAt),
            style: theme.textTheme.labelSmall,
          ),
          onTap: () => onTap(m),
        );
      },
    );
  }

  static TextSpan _highlightMatch(String text, String query, ThemeData theme) {
    final at = text.toLowerCase().indexOf(query.toLowerCase());
    if (at < 0) return TextSpan(text: text);
    // Start a little before the match so it is visible in two lines.
    final start = at > 40 ? at - 30 : 0;
    return TextSpan(
      children: [
        TextSpan(text: '${start > 0 ? '…' : ''}${text.substring(start, at)}'),
        TextSpan(
          text: text.substring(at, at + query.length),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
          ),
        ),
        TextSpan(text: text.substring(at + query.length)),
      ],
    );
  }
}

/// Holds the context of the item the quick-reaction bar floats over, so the
/// chat can measure where it is.
class _AnchorSlot {
  BuildContext? context;
}

class _AnchorProbe extends StatelessWidget {
  const _AnchorProbe({required this.slot, required this.child});

  final _AnchorSlot? slot;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    slot?.context = context;
    return child;
  }
}

/// Floats [child] just above (or below) the linked message, at the side the
/// message is on, and follows it while the list scrolls.
class _ReactionBarPosition extends StatelessWidget {
  const _ReactionBarPosition({
    required this.link,
    required this.outgoing,
    required this.above,
    required this.child,
  });

  /// Space the bar needs above its message.
  static const double room = 72;

  final LayerLink link;
  final bool outgoing;
  final bool above;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final end = outgoing != rtl;
    final x = end ? 1.0 : -1.0;
    return CompositedTransformFollower(
      link: link,
      showWhenUnlinked: false,
      targetAnchor: Alignment(x, above ? -1 : 1),
      followerAnchor: Alignment(x, above ? 1 : -1),
      offset: Offset(-x * Spacing.m, above ? 0 : Spacing.xs),
      child: child,
    );
  }
}
