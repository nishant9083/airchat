import 'dart:async';

import 'package:airchat/app/android/background.dart';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/features/chat/chat_view.dart';
import 'package:airchat/features/chat/widgets/chat_dialogs.dart';
import 'package:airchat/features/chat/widgets/contact_info.dart';
import 'package:airchat/features/home/open_chat_requests.dart';
import 'package:airchat/features/home/widgets/call_log_list.dart';
import 'package:airchat/features/home/widgets/chat_list.dart';
import 'package:airchat/features/home/widgets/nearby_list.dart';
import 'package:airchat/features/whats_new/whats_new.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/shared/layout/window_size.dart';
import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:airchat/shared/widgets/empty_state.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The home screen's sections.
enum HomeTab {
  chats(Icons.chat_bubble_outline, Icons.chat_bubble),
  nearby(Icons.wifi_tethering, Icons.wifi_tethering),
  calls(Icons.call_outlined, Icons.call);

  const HomeTab(this.icon, this.selectedIcon);

  final IconData icon;
  final IconData selectedIcon;

  /// The tab's name in the current language.
  String label(BuildContext context) => switch (this) {
    chats => context.l10n.tabChats,
    nearby => context.l10n.tabNearby,
    calls => context.l10n.tabCalls,
  };
}

/// The home screen's layout, one for every window size:
///
/// * compact: one pane, bottom navigation bar; chats open as pages;
/// * medium: one pane, navigation rail;
/// * expanded: rail, list and the open chat side by side;
/// * large: as expanded, with room for contact info beside the chat.
///
/// See `docs/features/home.md`.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({
    super.key,
    required this.onStartDiscovery,
    required this.onStopDiscovery,
    this.discoveryError,
    this.showWhatsNew = true,
  });

  final VoidCallback onStartDiscovery;
  final VoidCallback onStopDiscovery;
  final String? discoveryError;

  /// Shows "what's new" once after an update.
  final bool showWhatsNew;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  HomeTab _tab = HomeTab.chats;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  /// The chat shown beside the list on wide windows.
  String? _openPeerId;

  /// Whether contact info shows beside the open chat (large windows).
  bool _infoOpen = false;

  /// Chats selected for actions (long-press in the chat list). While any
  /// are, the top bar shows their actions.
  final _selection = <String>{};
  bool get _selecting => _selection.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.showWhatsNew) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(maybeShowWhatsNew(context)),
      );
    }
    // Chats asked for from outside (a tapped notification), including one
    // asked for before this screen was built.
    ref.listenManual(
      openChatRequestsProvider,
      (_, _) => _openRequested(),
      fireImmediately: true,
    );
  }

  void _openRequested() {
    final peerId = ref.read(openChatRequestsProvider).take();
    if (peerId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _select(HomeTab.chats);
      unawaited(_open(peerId));
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Opens the chat with [peerId]: beside the list when there is room,
  /// otherwise as a page. [name] adds the device as a contact first (from
  /// Nearby). Connects in the background if it is on the network.
  Future<void> _open(String peerId, {String? name}) async {
    if (name != null) {
      await ref.read(chatServiceProvider).ensurePeer(peerId, displayName: name);
    }
    if (ref.read(connectionStateProvider).presenceOf(peerId) ==
        Presence.available) {
      unawaited(
        ref
            .read(connectionServiceProvider)
            .connectToDevice(peerId)
            .catchError((Object e) => log('Connect to $peerId failed: $e')),
      );
    }
    if (!mounted) return;
    if (context.windowSize.showsTwoPanes) {
      setState(() => _openPeerId = peerId);
    } else {
      await context.openChat(peerId);
    }
  }

  void _select(HomeTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _search.clear();
      _selection.clear();
    });
  }

  // --- Chat selection ------------------------------------------------------

  void _toggleChat(String peerId) => setState(() {
    if (!_selection.remove(peerId)) _selection.add(peerId);
  });

  void _endSelection() => setState(_selection.clear);

  /// The selected chats that are still there, in list order.
  List<ChatSummary> get _selected => [
    for (final c in ref.read(chatListProvider).value ?? const <ChatSummary>[])
      if (_selection.contains(c.peer.id)) c,
  ];

  void _selectAll() => setState(() {
    final all = ref.read(chatListProvider).value ?? const <ChatSummary>[];
    _selection.addAll([
      for (final c in filterChats(all, _search.text)) c.peer.id,
    ]);
  });

  Future<void> _pinSelected({required bool pin}) async {
    final ids = [for (final c in _selected) c.peer.id];
    final ok = await ref.read(chatServiceProvider).setPinned(ids, pinned: pin);
    if (!mounted) return;
    if (!ok) {
      SnackbarUtil.show(
        context,
        message: 'You can pin up to ${ChatService.maxPinned} chats',
      );
      return;
    }
    _endSelection();
  }

  Future<void> _markSelectedRead() async {
    final chat = ref.read(chatServiceProvider);
    for (final c in _selected) {
      if (c.unreadCount > 0) await chat.markRead(c.peer.id);
    }
    if (mounted) _endSelection();
  }

  Future<void> _clearSelected() async {
    final chats = _selected;
    final answer = await confirmClearChat(context, count: chats.length);
    if (answer == null) return;
    final chat = ref.read(chatServiceProvider);
    for (final c in chats) {
      await chat.clearConversation(c.peer.id, deleteMedia: answer.deleteMedia);
    }
    if (mounted) _endSelection();
  }

  Future<void> _deleteSelected() async {
    final chats = _selected;
    final answer = await confirmDeleteChats(
      context,
      names: [for (final c in chats) c.peer.displayName],
    );
    if (answer == null) return;
    final chat = ref.read(chatServiceProvider);
    for (final c in chats) {
      await chat.deleteChat(c.peer.id, deleteMedia: answer.deleteMedia);
    }
    if (!mounted) return;
    setState(() {
      if (_selection.contains(_openPeerId)) _openPeerId = null;
      _selection.clear();
    });
  }

  /// The top bar while chats are selected: how many, pin, delete, and more.
  PreferredSizeWidget _selectionBar() {
    final chats = _selected;
    final allPinned =
        chats.isNotEmpty && chats.every((c) => c.peer.pinnedAt != null);
    final anyUnread = chats.any((c) => c.unreadCount > 0);
    final all = ref.read(chatListProvider).value ?? const <ChatSummary>[];
    final everyShown = filterChats(
      all,
      _search.text,
    ).every((c) => _selection.contains(c.peer.id));
    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close),
        onPressed: _endSelection,
      ),
      title: Text('${_selection.length}'),
      actions: [
        IconButton(
          tooltip: allPinned ? 'Unpin' : 'Pin',
          icon: Icon(allPinned ? Icons.push_pin : Icons.push_pin_outlined),
          onPressed: () => unawaited(_pinSelected(pin: !allPinned)),
        ),
        IconButton(
          tooltip: chats.length == 1 ? 'Delete chat' : 'Delete chats',
          icon: const Icon(Icons.delete_outline),
          onPressed: () => unawaited(_deleteSelected()),
        ),
        PopupMenuButton<String>(
          tooltip: 'More options',
          onSelected: (v) => switch (v) {
            'all' => _selectAll(),
            'read' => unawaited(_markSelectedRead()),
            'clear' => unawaited(_clearSelected()),
            _ => null,
          },
          itemBuilder: (_) => [
            if (!everyShown)
              const PopupMenuItem(value: 'all', child: Text('Select all')),
            if (anyUnread)
              const PopupMenuItem(value: 'read', child: Text('Mark as read')),
            PopupMenuItem(
              value: 'clear',
              child: Text(chats.length == 1 ? 'Clear chat' : 'Clear chats'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _onBack() async {
    if (_selecting) {
      _endSelection();
      return;
    }
    if (_tab != HomeTab.chats) {
      _select(HomeTab.chats);
      return;
    }
    // Like the Home button: AirChat keeps running and stays reachable.
    await moveAppToBackground();
  }

  Widget _list() => switch (_tab) {
    HomeTab.chats => ChatList(
      query: _search.text,
      selectedPeerId: _openPeerId,
      onOpen: _open,
      onFindDevices: () => _select(HomeTab.nearby),
      selection: _selection,
      onSelect: _toggleChat,
    ),
    HomeTab.nearby => NearbyList(
      query: _search.text,
      error: widget.discoveryError,
      onStartDiscovery: widget.onStartDiscovery,
      onStopDiscovery: widget.onStopDiscovery,
      onOpen: (id, name) => _open(id, name: name),
    ),
    HomeTab.calls => CallLogList(query: _search.text, onOpen: _open),
  };

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(
      Spacing.l,
      Spacing.xs,
      Spacing.l,
      Spacing.s,
    ),
    child: SearchBar(
      controller: _search,
      focusNode: _searchFocus,
      hintText: 'Search ${_tab.label(context).toLowerCase()}',
      leading: const Icon(Icons.search),
      elevation: const WidgetStatePropertyAll(0),
      constraints: const BoxConstraints(minHeight: 48),
      onChanged: (_) => setState(() {}),
      trailing: [
        if (_search.text.isNotEmpty)
          IconButton(
            tooltip: 'Clear search',
            icon: const Icon(Icons.close),
            onPressed: () => setState(_search.clear),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = context.windowSize;
    final unread = ref.watch(unreadTotalProvider).value ?? 0;
    // Keeps the selection to chats that still exist (one may be deleted
    // from the open chat, or by clearing data).
    final chatIds = {
      for (final c in ref.watch(chatListProvider).value ?? <ChatSummary>[])
        c.peer.id,
    };
    if (ref.read(chatListProvider).hasValue) {
      _selection.retainAll(chatIds);
    }

    Widget icon(HomeTab tab, {required bool selected}) {
      final i = Icon(selected ? tab.selectedIcon : tab.icon);
      return tab == HomeTab.chats && unread > 0
          ? Badge(label: Text(unread > 99 ? '99+' : '$unread'), child: i)
          : i;
    }

    final listPane = Column(
      children: [
        _searchField(),
        Expanded(child: _list()),
      ],
    );

    final Widget body;
    if (!size.usesRail) {
      body = Scaffold(
        appBar: _selecting
            ? _selectionBar()
            : AppBar(
                title: const Text('AirChat'),
                actions: [_settingsButton(context)],
              ),
        body: listPane,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab.index,
          onDestinationSelected: (i) => _select(HomeTab.values[i]),
          destinations: [
            for (final tab in HomeTab.values)
              NavigationDestination(
                icon: icon(tab, selected: false),
                selectedIcon: icon(tab, selected: true),
                label: tab.label(context),
              ),
          ],
        ),
      );
    } else {
      final openPeer = size.showsTwoPanes ? _openPeerId : null;
      final showInfo =
          size == WindowSize.large && _infoOpen && openPeer != null;
      body = Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _tab.index,
                onDestinationSelected: (i) => _select(HomeTab.values[i]),
                labelType: NavigationRailLabelType.all,
                groupAlignment: -0.9,
                trailing: Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: Spacing.l),
                      child: _settingsButton(context),
                    ),
                  ),
                ),
                destinations: [
                  for (final tab in HomeTab.values)
                    NavigationRailDestination(
                      icon: icon(tab, selected: false),
                      selectedIcon: icon(tab, selected: true),
                      label: Text(tab.label(context)),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              if (!size.showsTwoPanes)
                Expanded(
                  child: _ListWithTitle(
                    title: _tab.label(context),
                    bar: _selecting ? _selectionBar() : null,
                    child: listPane,
                  ),
                )
              else ...[
                SizedBox(
                  width: 360,
                  child: _ListWithTitle(
                    title: _tab.label(context),
                    bar: _selecting ? _selectionBar() : null,
                    child: listPane,
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: openPeer == null
                      ? const EmptyState(
                          icon: Icons.forum_outlined,
                          illustration: AirChatLogo(size: 88),
                          title: 'AirChat',
                          message:
                              'Pick a chat, or find devices on this network '
                              'under Nearby.',
                        )
                      : CallbackShortcuts(
                          bindings: {
                            const SingleActivator(
                              LogicalKeyboardKey.escape,
                            ): () =>
                                setState(() => _openPeerId = null),
                          },
                          child: ChatView(
                            key: const ValueKey('detail'),
                            peerId: openPeer,
                            infoOpen: showInfo,
                            onToggleInfo: size == WindowSize.large
                                ? () => setState(() => _infoOpen = !_infoOpen)
                                : null,
                          ),
                        ),
                ),
                if (showInfo) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: 340,
                    child: Material(
                      child: ContactInfo(
                        peerId: openPeer,
                        onClose: () => setState(() => _infoOpen = false),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onBack());
      },
      child: CallbackShortcuts(
        bindings: {
          if (_selecting)
            const SingleActivator(LogicalKeyboardKey.escape): _endSelection,
          for (final tab in HomeTab.values)
            primaryShortcut(
              LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + tab.index),
            ): () =>
                _select(tab),
          primaryShortcut(LogicalKeyboardKey.keyK): _searchFocus.requestFocus,
          primaryShortcut(LogicalKeyboardKey.comma): () =>
              unawaited(context.openSettings()),
          primaryShortcut(LogicalKeyboardKey.slash): () =>
              unawaited(showShortcutsDialog(context)),
        },
        // Takes focus so the shortcuts work before anything is clicked.
        child: Focus(autofocus: true, child: body),
      ),
    );
  }

  Widget _settingsButton(BuildContext context) => IconButton(
    tooltip: 'Settings',
    icon: const Icon(Icons.settings_outlined),
    onPressed: () => context.openSettings(),
  );
}

/// The list pane's title on rail layouts (compact layouts use the app bar).
class _ListWithTitle extends StatelessWidget {
  const _ListWithTitle({required this.title, required this.child, this.bar});

  final String title;
  final Widget child;

  /// Shown instead of the title while chats are selected.
  final PreferredSizeWidget? bar;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (bar case final bar?)
        SizedBox(height: bar.preferredSize.height, child: bar)
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.xl,
            Spacing.l,
            Spacing.xl,
            Spacing.s,
          ),
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
      Expanded(child: child),
    ],
  );
}
