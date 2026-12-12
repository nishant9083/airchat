import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/data/models/chat_message.dart';
import 'package:airchat/data/models/chat_user.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/home/home_screen_desktop.dart';
import 'package:airchat/features/home/home_screen_mobile.dart';
import 'package:airchat/features/onboarding/display_name_prompt.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  StreamSubscription<Map<String, dynamic>>? _deviceStream;
  StreamSubscription<Map<String, dynamic>>? _messageSubscription;
  StreamSubscription<Map<String, dynamic>>? _fileSubscription;
  String? _error;
  late TabController _tabController;
  Box<ChatUser> get _userBox => Hive.box<ChatUser>('chat_users');

  final TextEditingController _searchController = TextEditingController();
  bool _isChatTab = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index == 0) {
        setState(() {
          _isChatTab = true;
        });
      } else {
        setState(() {
          _isChatTab = false;
        });
      }
    });
    final connProvider = Provider.of<ConnectionStateProvider>(
      context,
      listen: false,
    );
    final callProvider = Provider.of<CallStateProvider>(context, listen: false);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await showDisplayNamePrompt(context);
      await _startDiscovery(connProvider);
      await ConnectionService.startServer();
    });
    _setupEventListeners(connProvider, callProvider);
  }

  void _setupEventListeners(
    ConnectionStateProvider connProvider,
    CallStateProvider callProvider,
  ) {
    _deviceStream = ConnectionService.discoveredDevicesStream.listen(
      (event) {
        if (event['type'] == 'found') {
          connProvider.setDiscovered(
            event['id'] as String,
            event['name'] as String? ?? 'Unknown',
          );
        }
        if (event['type'] == 'off') {
          connProvider.clearAll();
        }
      },
      onError: (Object e) {
        setState(() {
          _error = e.toString();
        });
      },
    );

    _messageSubscription = ConnectionService.messageEventsStream.listen((
      event,
    ) async {
      final user = await _userForEvent(event, connProvider);
      final senderName = event['name'] as String?;
      final text = event['message'] as String? ?? '';
      if (event['type'] == 'call') {
        if (text == '__CALL_INVITE__' &&
            connProvider.appState != AppLifecycleState.resumed) {
          await NotificationUtil.showIncomingCall(
            id: _notificationId(),
            callerName: senderName ?? 'Unknown',
          );
        }
        return;
      }
      user.messages.add(
        ChatMessage(
          id: event['timestamp'] as String,
          senderId: user.id,
          text: text,
          timestamp: DateTime.now(),
          isMe: false,
          isRead: connProvider.inChatUserId == user.id,
          type: 'text',
        ),
      );
      user.lastSeen = DateTime.now();
      await user.save();
      if (connProvider.appState != AppLifecycleState.resumed) {
        await NotificationUtil.showNotification(
          id: _notificationId(),
          title: senderName ?? 'New Message',
          body: text,
        );
      }
    });

    _fileSubscription = ConnectionService.fileEventsStream.listen((
      event,
    ) async {
      final user = await _userForEvent(event, connProvider);
      final fileName = event['fileName'] as String?;
      user.messages.add(
        ChatMessage(
          id: event['timestamp'] as String,
          senderId: user.id,
          text: '',
          timestamp: DateTime.now(),
          isMe: false,
          isRead: connProvider.inChatUserId == user.id,
          type: event['fileType'] as String? ?? 'file',
          fileName: fileName,
          filePath: event['filePath'] as String?,
          transferProgress: 0,
          status: TransferStatus.inProgress,
        ),
      );
      await user.save();
      if (connProvider.appState != AppLifecycleState.resumed) {
        await NotificationUtil.showNotification(
          id: _notificationId(),
          title: event['name'] as String? ?? 'New Message',
          body: fileName ?? '',
        );
      }
    });
  }

  static int _notificationId() =>
      DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;

  /// Returns the stored chat for the sender of [event], creating it on first
  /// contact and keeping the display name current.
  Future<ChatUser> _userForEvent(
    Map<String, dynamic> event,
    ConnectionStateProvider connProvider,
  ) async {
    final userId = event['from'] as String;
    final name = event['name'] as String?;
    connProvider.setDiscovered(userId, name ?? 'Unknown');
    final existing = _userBox.get(userId);
    if (existing != null) {
      if (name != null) existing.name = name;
      return existing;
    }
    final user = ChatUser(
      id: userId,
      name: name ?? 'Unknown',
      lastSeen: DateTime.now(),
      messages: [],
    );
    await _userBox.put(userId, user);
    return user;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final connProvider = Provider.of<ConnectionStateProvider>(
      context,
      listen: false,
    );
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(NotificationUtil.cancelAll());
        if (connProvider.appState == AppLifecycleState.hidden) {
          unawaited(_refreshConnectionState(connProvider));
        }
        connProvider.setAppState(AppLifecycleState.resumed);
        break;
      case AppLifecycleState.inactive:
        connProvider.setAppState(AppLifecycleState.inactive);
        break;
      case AppLifecycleState.detached:
        // connProvider.setAppState(AppLifecycleState.detached);
        break;
      case AppLifecycleState.hidden:
        connProvider.setAppState(AppLifecycleState.hidden);
        break;
      case AppLifecycleState.paused:
        connProvider.setAppState(AppLifecycleState.paused);
        break;
    }
  }

  Future<void> _refreshConnectionState(
    ConnectionStateProvider connProvider,
  ) async {
    try {
      final discoveredUsers = await ConnectionService.getDiscoveredUsers();
      await ConnectionService.stopDiscovery();
      await ConnectionService.startDiscovery();
      connProvider.clearAll();
      for (final user in discoveredUsers) {
        connProvider.setDiscovered(
          user['id'] as String,
          user['name'] as String,
        );
      }
    } catch (e) {
      log('Error refreshing connection state: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    _deviceStream?.cancel();
    _messageSubscription?.cancel();
    _fileSubscription?.cancel();
    ConnectionService.stopDiscovery();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _startDiscovery(ConnectionStateProvider connProvider) async {
    setState(() {
      _error = null;
    });
    try {
      if (connProvider.discovering) {
        await ConnectionService.stopDiscovery();
      }
      connProvider.setDiscovering(true);
      await ConnectionService.startDiscovery();
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
      connProvider.setDiscovering(false);
    }
  }

  void _stopDiscovery() {
    final connProvider = Provider.of<ConnectionStateProvider>(
      context,
      listen: false,
    );
    connProvider.setDiscovering(false);
    ConnectionService.stopDiscovery();
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return HomeScreenDesktop(
        error: _error,
        tabController: _tabController,
        userBox: _userBox,
        searchController: _searchController,
        isChatTab: _isChatTab,
        startDiscovery: _startDiscovery,
        stopDiscovery: _stopDiscovery,
      );
    } else {
      return HomeScreenMobile(
        error: _error,
        tabController: _tabController,
        userBox: _userBox,
        searchController: _searchController,
        isChatTab: _isChatTab,
        startDiscovery: _startDiscovery,
        stopDiscovery: _stopDiscovery,
      );
    }
  }
}
