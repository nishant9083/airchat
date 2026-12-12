import 'dart:async';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/transport/calls/lan_call_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_trust.dart';

class ConnectionService {
  static final LanConnectionService _lan = LanConnectionService();

  // Call signaling
  static final StreamController<Map<String, dynamic>> _callEventsController =
      StreamController.broadcast();
  static Stream<Map<String, dynamic>> get callEventsStream =>
      _callEventsController.stream;

  static Future<void> sendCallInvite(String userId, String id) async {
    await sendMessage(id, userId, '__CALL_INVITE__', 'call');
    _callEventsController.add({
      'type': 'call_outgoing',
      'from': userId,
      'id': id,
    });
  }

  static Future<void> sendCallAccept(String userId) async {
    final id = DateTime.now().toIso8601String();
    await sendMessage(id, userId, '__CALL_ACCEPT__', 'call');
    _callEventsController.add({
      'type': 'call_accept_incoming',
      'from': userId,
      'id': id,
    });
    final peer = await _findConnectedPeerById(userId);
    await LanCallService().startBidirectionalCall(peer!.ip);
  }

  static Future<void> sendCallReject(String userId) async {
    final id = DateTime.now().toIso8601String();
    await sendMessage(id, userId, '__CALL_REJECT__', 'call');
    // _callEventsController
    //     .add({'type': 'call_reject', 'from': userId, 'id': id});
  }

  static Future<void> sendCallEnd(String userId, String id) async {
    await sendMessage(id, userId, '__CALL_END__', 'call');
    // _callEventsController.add({'type': 'call_end', 'from': userId, 'id': id});
  }

  /// Enables protocol v2: handshakes are signed with [identity] and peers'
  /// keys are checked with [trust]. Call before discovery starts.
  static void configureSecurity({
    required DeviceIdentity identity,
    required PeerTrust trust,
  }) {
    _lan
      ..identity = identity
      ..trust = trust;
  }

  static Stream<Map<String, dynamic>> get receiptEventsStream =>
      _lan.receiptEventStream;

  static Stream<String> get peerConnectedStream => _lan.peerConnectedStream;

  static bool isConnected(String userId) =>
      _lan.connectedPeerIds.value.contains(userId);

  /// Protocol version of the connection to [userId], or null.
  static int? protocolOf(String userId) => _lan.protocolOf(userId);

  static Future<void> sendReceipt(
    String userId,
    String status,
    List<String> ids,
  ) => _lan.sendReceipt(userId, status, ids);

  /// Keep (or stop) trying to connect to [userId] whenever it is on the
  /// network.
  static void setWanted(String userId, {required bool wanted}) =>
      _lan.setWanted(userId, wanted: wanted);

  /// The display name a discovered peer announces, if it is on the network.
  static String? peerName(String userId) {
    for (final peer in _lan.discoveredPeers.value) {
      if (peer.userId == userId) return peer.name;
    }
    return null;
  }

  // Listen for incoming call messages and add to callEventsStream
  static void listenForCallEvents() {
    messageEventsStream.listen((event) async {
      final msg = event['message'] as String?;
      final from = event['from'] as String?;
      final id = event['timestamp'] as String?;
      if (msg == '__CALL_INVITE__') {
        _callEventsController.add({
          'type': 'call_invite',
          'from': from,
          'id': id,
        });
      } else if (msg == '__CALL_ACCEPT__') {
        final peer = await _findConnectedPeerById(from!);
        _callEventsController.add({
          'type': 'call_accept',
          'from': from,
          'id': id,
        });
        await LanCallService().startBidirectionalCall(peer!.ip);
      } else if (msg == '__CALL_REJECT__') {
        _callEventsController.add({
          'type': 'call_reject',
          'from': from,
          'id': id,
        });
      } else if (msg == '__CALL_END__') {
        await LanCallService().endCall();
        _callEventsController.add({'type': 'call_end', 'from': from, 'id': id});
      }
    });
  }

  // Streams for UI compatibility
  static Stream<Map<String, dynamic>> get discoveredDevicesStream => _lan
      .discoveredPeersStream
      .map((peers) => peers.cast<LanPeer>())
      .asyncExpand((peers) {
        if (peers.isEmpty) {
          return Stream.value({'type': 'off'});
        }
        return Stream.fromIterable(
          peers.map(
            (peer) => {
              'type': 'found',
              'id': peer.userId,
              'name': peer.name,
              'ip': peer.ip,
              'port': peer.port,
            },
          ),
        );
      });

  static Stream<Map<String, dynamic>> get messageEventsStream =>
      _lan.messageEventStream;

  static Stream<Map<String, dynamic>> get fileEventsStream =>
      _lan.fileEventStream;

  static Stream<Map<String, dynamic>> get fileTransferProgressStream =>
      _lan.fileTransferProgressStream;

  // Discovery/Advertising (LAN: only discovery is needed)
  static Future<void> startDiscovery() async {
    final settingsBox = HiveBoxes.settingsBox;
    final userId = settingsBox.get(SettingsKeys.userId) as String;
    final displayName =
        settingsBox.get(SettingsKeys.displayName, defaultValue: 'AirChatUser')
            as String;
    final tcpPort =
        settingsBox.get(SettingsKeys.tcpPort, defaultValue: 40402) as int;
    await _lan.startService(
      userId: userId,
      name: displayName,
      tcpPort: tcpPort,
    );
  }

  static Future<void> startServer() async {
    await _lan.startServer();
  }

  static Future<void> stopDiscovery() => _lan.stopDiscovery();

  /// Connects to a device by IP address and port; completes with its
  /// userId. See [LanConnectionService.connectToAddress].
  static Future<String> connectToAddress(String host, int port) =>
      _lan.connectToAddress(host, port);

  /// This device's addresses and port, to tell someone who wants to
  /// connect by address.
  static Future<List<String>> localAddresses() => _lan.localAddresses();

  static int get tcpPort =>
      HiveBoxes.settingsBox.get(SettingsKeys.tcpPort, defaultValue: 40402)
          as int;

  // Advertising is not needed for LAN, but keep for UI compatibility
  static Future<void> startAdvertising() async {
    // No-op for LAN
  }

  static Future<void> stopAdvertising() async {
    // No-op for LAN
  }

  // Connect to device (not needed for LAN, but keep for UI compatibility)
  static Future<void> connectToDevice(String userId) async {
    final peer = await _findPeerById(userId);
    if (peer == null) return;
    await _lan.connectToPeer(peer);
  }

  // Send a message to a peer
  static Future<String> sendMessage(
    String id,
    String userId,
    String message,
    String type,
  ) async {
    final peer = await _findConnectedPeerById(userId);
    if (peer == null) throw Exception('Peer not found');
    await _lan.sendMessage(id, peer, message, type);
    // Return a timestamp as a fake message ID for compatibility
    return DateTime.now().toIso8601String();
  }

  // Send a file to a peer
  static Future<String> sendFile(
    String id,
    String userId,
    String filePath,
    String fileName,
  ) async {
    final peer = await _findConnectedPeerById(userId);
    if (peer == null) throw Exception('Peer not found');
    await _lan.sendFile(id, peer, filePath, fileName: fileName);
    // Return a timestamp as a fake file ID for compatibility
    return DateTime.now().toIso8601String();
  }

  // Get connected users (for UI refresh)
  static Future<List<Map<String, dynamic>>> getConnectedUsers() async {
    // For LAN, all discovered peers are considered available
    final peers = _lan.discoveredPeers.value;
    return peers.map((p) => {'id': p.userId, 'name': p.name}).toList();
  }

  // Get discovered users (for UI refresh)
  static Future<List<Map<String, dynamic>>> getDiscoveredUsers() async {
    final peers = _lan.discoveredPeers.value;
    return peers.map((p) => {'id': p.userId, 'name': p.name}).toList();
  }

  // Helper to find a peer by userId
  static Future<LanPeer?> _findPeerById(String userId) async {
    final peers = _lan.discoveredPeers.value;
    try {
      return peers.firstWhere((p) => p.userId == userId);
    } catch (_) {
      return null;
    }
  }

  static Future<LanPeer?> _findConnectedPeerById(String userId) async {
    final peers = _lan.connectedPeers;
    try {
      return peers.firstWhere((p) => p.userId == userId);
    } catch (_) {
      return null;
    }
  }
}
