import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

final connectionStateProvider = ChangeNotifierProvider<ConnectionStateProvider>(
  (ref) => ConnectionStateProvider(),
);

/// UI-facing connection state: discovered peers, which chat is open, and
/// the app lifecycle state. Rebuilds listeners when a peer connects or
/// disconnects.
class ConnectionStateProvider extends ChangeNotifier {
  ConnectionStateProvider() {
    LanConnectionService().connectedPeerIds.addListener(notifyListeners);
  }

  @override
  void dispose() {
    LanConnectionService().connectedPeerIds.removeListener(notifyListeners);
    super.dispose();
  }

  final Map<String, String> discovered = {}; // userId -> name
  String? inChatUserId;
  bool discovering = false;
  AppLifecycleState appState = AppLifecycleState.resumed;

  // Use LAN backend's connected peers
  List<LanPeer> get connectedPeers => LanConnectionService().connectedPeers;

  void setAppState(AppLifecycleState state) {
    appState = state;
    notifyListeners();
  }

  void setInChatUserId(String? userId) {
    inChatUserId = userId;
    notifyListeners();
  }

  void setDiscovering(bool value) {
    discovering = value;
    notifyListeners();
  }

  void setDiscovered(String userId, String name) {
    discovered[userId] = name;
    notifyListeners();
  }

  void removeDiscovered(String userId) {
    discovered.remove(userId);
    notifyListeners();
  }

  void clearAll() {
    discovered.clear();
    notifyListeners();
  }
}
