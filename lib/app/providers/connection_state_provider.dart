import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

final connectionStateProvider = ChangeNotifierProvider<ConnectionStateProvider>(
  (ref) => ConnectionStateProvider(ref.watch(connectionServiceProvider)),
);

/// UI-facing connection state: discovered and connected peers, which chat is
/// open, and the app lifecycle state. Notifies listeners whenever a peer is
/// discovered, leaves, connects or disconnects.
class ConnectionStateProvider extends ChangeNotifier {
  ConnectionStateProvider(this._connection) {
    _connection.connectedPeerIds.addListener(notifyListeners);
    _connection.discoveredPeers.addListener(notifyListeners);
  }

  final ConnectionService _connection;

  @override
  void dispose() {
    _connection.connectedPeerIds.removeListener(notifyListeners);
    _connection.discoveredPeers.removeListener(notifyListeners);
    super.dispose();
  }

  String? inChatUserId;
  bool discovering = false;
  AppLifecycleState appState = AppLifecycleState.resumed;

  /// Devices on the network, by userId → announced name.
  Map<String, String> get discovered => {
    for (final peer in _connection.discoveredPeers.value)
      peer.userId: peer.name,
  };

  List<LanPeer> get connectedPeers => _connection.lan.connectedPeers;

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
}
