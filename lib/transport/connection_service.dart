import 'dart:async';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/transport/calls/lan_call_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's transport. Created once at startup (see `app/bootstrap.dart`).
/// Screens read it with `ref.read(connectionServiceProvider)`.
final connectionServiceProvider = Provider<ConnectionService>(
  (ref) =>
      throw UnimplementedError('connectionServiceProvider is not overridden'),
);

/// Plays a call's audio once both sides agreed to talk. The app uses
/// [LanCallAudio]; M4 replaces it with WebRTC.
abstract interface class CallAudio {
  Future<void> start(String peerIp);
  Future<void> stop();
}

/// [CallAudio] over the raw-PCM [LanCallService].
class LanCallAudio implements CallAudio {
  const LanCallAudio();

  @override
  Future<void> start(String peerIp) =>
      LanCallService().startBidirectionalCall(peerIp);

  @override
  Future<void> stop() => LanCallService().endCall();
}

/// What the UI and `ChatService` use to reach other devices: discovery,
/// connections, messages, files, receipts, and call signalling.
///
/// Wraps one [LanConnectionService] and adds what is app-specific: reading
/// the user's settings, looking peers up by id, and turning call control
/// messages into [callEvents]. See `docs/transport/overview.md`.
class ConnectionService {
  ConnectionService(this.lan, {CallAudio audio = const LanCallAudio()})
    : _audio = audio;

  final LanConnectionService lan;
  final CallAudio _audio;

  StreamSubscription<Map<String, dynamic>>? _callSignalSub;

  // ---------------------------------------------------------------------------
  // Setup and discovery
  // ---------------------------------------------------------------------------

  /// Enables protocol v2: handshakes are signed with [identity] and peers'
  /// keys are checked with [trust]. Call before discovery starts.
  void configureSecurity({
    required DeviceIdentity identity,
    required PeerTrust trust,
  }) {
    lan
      ..identity = identity
      ..trust = trust;
  }

  /// Starts discovery with the user id, name and port from settings.
  Future<void> startDiscovery() {
    final settings = HiveBoxes.settingsBox;
    return lan.startService(
      userId: settings.get(SettingsKeys.userId) as String,
      name:
          settings.get(SettingsKeys.displayName, defaultValue: 'AirChatUser')
              as String,
      tcpPort: tcpPort,
    );
  }

  Future<void> stopDiscovery() => lan.stopDiscovery();

  Future<void> startServer() => lan.startServer();

  /// The TCP port from settings.
  int get tcpPort =>
      HiveBoxes.settingsBox.get(SettingsKeys.tcpPort, defaultValue: 40402)
          as int;

  /// Every device found on the network, connected or not.
  ValueListenable<List<LanPeer>> get discoveredPeers => lan.discoveredPeers;

  /// Ids of peers with an open, encrypted connection.
  ValueListenable<Set<String>> get connectedPeerIds => lan.connectedPeerIds;

  /// The display name a discovered peer announces, if it is on the network.
  String? peerName(String userId) =>
      _find(lan.discoveredPeers.value, userId)?.name;

  /// Connects to [userId] if it has been discovered.
  Future<void> connectToDevice(String userId) async {
    final peer = _find(lan.discoveredPeers.value, userId);
    if (peer != null) await lan.connectToPeer(peer);
  }

  /// Connects to a device by IP address and port; completes with its
  /// userId. See [LanConnectionService.connectToAddress].
  Future<String> connectToAddress(String host, int port) =>
      lan.connectToAddress(host, port);

  /// This device's addresses, to tell someone who wants to connect by
  /// address.
  Future<List<String>> localAddresses() => lan.localAddresses();

  // ---------------------------------------------------------------------------
  // Messages, files, receipts (used by ChatService)
  // ---------------------------------------------------------------------------

  Stream<Map<String, dynamic>> get messageEvents => lan.messageEventStream;
  Stream<Map<String, dynamic>> get fileEvents => lan.fileEventStream;
  Stream<Map<String, dynamic>> get transferProgress =>
      lan.fileTransferProgressStream;
  Stream<Map<String, dynamic>> get receiptEvents => lan.receiptEventStream;
  Stream<String> get peerConnected => lan.peerConnectedStream;

  bool isConnected(String userId) =>
      lan.connectedPeerIds.value.contains(userId);

  /// Protocol version of the connection to [userId], or null.
  int? protocolOf(String userId) => lan.protocolOf(userId);

  /// Keep (or stop) trying to connect to [userId] whenever it is on the
  /// network.
  void setWanted(String userId, {required bool wanted}) =>
      lan.setWanted(userId, wanted: wanted);

  Future<void> sendMessage(
    String id,
    String userId,
    String message,
    String type, {
    Map<String, dynamic>? extra,
  }) async =>
      lan.sendMessage(id, _connected(userId), message, type, extra: extra);

  /// Sends a reaction, edit or deletion; v2 peers only (see
  /// [LanConnectionService.sendAction]).
  Future<void> sendAction(String userId, Map<String, dynamic> action) =>
      lan.sendAction(userId, action);

  /// Throws `TransferInterrupted` if the connection drops mid-transfer.
  Future<void> sendFile(
    String id,
    String userId,
    String filePath,
    String fileName,
  ) async => lan.sendFile(id, _connected(userId), filePath, fileName: fileName);

  /// Stops a file transfer in either direction (see
  /// [LanConnectionService.cancelFile]).
  Future<void> cancelFile(String userId, String id) =>
      lan.cancelFile(userId, id);

  Future<void> sendReceipt(String userId, String status, List<String> ids) =>
      lan.sendReceipt(userId, status, ids);

  // ---------------------------------------------------------------------------
  // Call signalling (replaced by WebRTC signalling in M4)
  // ---------------------------------------------------------------------------

  final StreamController<Map<String, dynamic>> _callEvents =
      StreamController.broadcast();

  /// `{type, from, id}` with type `call_invite`, `call_outgoing`,
  /// `call_accept`, `call_accept_incoming`, `call_reject` or `call_end`.
  Stream<Map<String, dynamic>> get callEvents => _callEvents.stream;

  /// Turns incoming call control messages into [callEvents]. Calling it
  /// again does nothing.
  void listenForCallEvents() {
    _callSignalSub ??= messageEvents.listen((event) async {
      final msg = event['message'] as String?;
      final from = event['from'] as String?;
      final id = event['timestamp'] as String?;
      if (from == null) return;
      switch (msg) {
        case '__CALL_INVITE__':
          _callEvents.add({'type': 'call_invite', 'from': from, 'id': id});
        case '__CALL_ACCEPT__':
          _callEvents.add({'type': 'call_accept', 'from': from, 'id': id});
          await _startAudio(from);
        case '__CALL_REJECT__':
          _callEvents.add({'type': 'call_reject', 'from': from, 'id': id});
        case '__CALL_END__':
          await _audio.stop();
          _callEvents.add({'type': 'call_end', 'from': from, 'id': id});
      }
    });
  }

  Future<void> sendCallInvite(String userId, String id) async {
    await sendMessage(id, userId, '__CALL_INVITE__', 'call');
    _callEvents.add({'type': 'call_outgoing', 'from': userId, 'id': id});
  }

  Future<void> sendCallAccept(String userId) async {
    final id = DateTime.now().toIso8601String();
    await sendMessage(id, userId, '__CALL_ACCEPT__', 'call');
    _callEvents.add({'type': 'call_accept_incoming', 'from': userId, 'id': id});
    await _startAudio(userId);
  }

  Future<void> sendCallReject(String userId) => sendMessage(
    DateTime.now().toIso8601String(),
    userId,
    '__CALL_REJECT__',
    'call',
  );

  Future<void> sendCallEnd(String userId, String id) =>
      sendMessage(id, userId, '__CALL_END__', 'call');

  /// Ends the audio stream of the current call.
  Future<void> endCallAudio() => _audio.stop();

  Future<void> _startAudio(String userId) async {
    final peer = _find(lan.connectedPeers, userId);
    if (peer != null) await _audio.start(peer.ip);
  }

  // ---------------------------------------------------------------------------

  /// Stops listening for call signals.
  Future<void> dispose() async {
    await _callSignalSub?.cancel();
    _callSignalSub = null;
  }

  static LanPeer? _find(Iterable<LanPeer> peers, String userId) {
    for (final peer in peers) {
      if (peer.userId == userId) return peer;
    }
    return null;
  }

  LanPeer _connected(String userId) =>
      _find(lan.connectedPeers, userId) ??
      (throw StateError('Not connected to $userId'));
}
