import 'dart:async';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/features/home/home_shell.dart';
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
    with WidgetsBindingObserver {
  String? _error;

  // Read once: ref can't be used in dispose().
  late final ConnectionService _connection = ref.read(
    connectionServiceProvider,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final connProvider = ref.read(connectionStateProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await showDisplayNamePrompt(context);
      await _startDiscovery(connProvider);
      await _connection.startServer();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final connProvider = ref.read(connectionStateProvider);
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(NotificationUtil.cancelAll());
        if (connProvider.appState == AppLifecycleState.hidden) {
          unawaited(_refreshConnectionState());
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

  /// Restarts discovery after the app was hidden: sockets may have been
  /// closed by the OS in the meantime.
  Future<void> _refreshConnectionState() async {
    try {
      await _connection.stopDiscovery();
      await _connection.startDiscovery();
    } catch (e) {
      log('Error refreshing connection state: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_connection.stopDiscovery());
    super.dispose();
  }

  Future<void> _startDiscovery(ConnectionStateProvider connProvider) async {
    setState(() {
      _error = null;
    });
    try {
      if (connProvider.discovering) {
        await _connection.stopDiscovery();
      }
      connProvider.setDiscovering(true);
      await _connection.startDiscovery();
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
      connProvider.setDiscovering(false);
    }
  }

  void _stopDiscovery() {
    ref.read(connectionStateProvider).setDiscovering(false);
    unawaited(_connection.stopDiscovery());
  }

  @override
  Widget build(BuildContext context) => HomeShell(
    discoveryError: _error,
    onStartDiscovery: () =>
        unawaited(_startDiscovery(ref.read(connectionStateProvider))),
    onStopDiscovery: _stopDiscovery,
  );
}
