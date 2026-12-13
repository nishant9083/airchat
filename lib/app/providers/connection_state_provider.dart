import 'package:airchat/shared/widgets/peer_avatar.dart';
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

  /// Records which chat is on screen, for notifications. Doesn't notify:
  /// nothing on screen depends on it, and chats set it while mounting and
  /// unmounting, when listeners must not rebuild.
  void setInChatUserId(String? userId) => inChatUserId = userId;

  void setDiscovering(bool value) {
    discovering = value;
    notifyListeners();
  }
}

extension PresenceOf on ConnectionStateProvider {
  /// Whether [peerId] is connected, on the network, or offline.
  Presence presenceOf(String peerId) {
    if (connectedPeers.any((p) => p.userId == peerId)) {
      return Presence.connected;
    }
    if (discovered.containsKey(peerId)) return Presence.available;
    return Presence.offline;
  }
}
