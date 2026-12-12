import 'dart:async';
import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/features/home/home_screen_desktop.dart';
import 'package:airchat/features/home/home_screen_mobile.dart';
import 'package:airchat/features/onboarding/display_name_prompt.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  StreamSubscription<Map<String, dynamic>>? _deviceStream;
  String? _error;
  late TabController _tabController;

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
    final connProvider = ref.read(connectionStateProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await showDisplayNamePrompt(context);
      await _startDiscovery(connProvider);
      await ConnectionService.startServer();
    });
    _setupEventListeners(connProvider);
  }

  void _setupEventListeners(ConnectionStateProvider connProvider) {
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

    // Incoming messages and files are stored by ChatService (see
    // data/chat_service.dart), which runs for the whole app lifetime.
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final connProvider = ref.read(connectionStateProvider);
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
    final connProvider = ref.read(connectionStateProvider);
    connProvider.setDiscovering(false);
    ConnectionService.stopDiscovery();
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return HomeScreenDesktop(
        error: _error,
        tabController: _tabController,
        searchController: _searchController,
        isChatTab: _isChatTab,
        startDiscovery: _startDiscovery,
        stopDiscovery: _stopDiscovery,
      );
    } else {
      return HomeScreenMobile(
        error: _error,
        tabController: _tabController,
        searchController: _searchController,
        isChatTab: _isChatTab,
        startDiscovery: _startDiscovery,
        stopDiscovery: _stopDiscovery,
      );
    }
  }
}
