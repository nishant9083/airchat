import 'dart:async';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

/// The app's transport. Created once at startup (see `app/bootstrap.dart`).
/// Screens read it with `ref.read(connectionServiceProvider)`.
final connectionServiceProvider = Provider<ConnectionService>(
  (ref) =>
      throw UnimplementedError('connectionServiceProvider is not overridden'),
);

/// What the UI and `ChatService` use to reach other devices: discovery,
/// connections, messages, files, receipts, and call signalling.
///
/// Wraps one [LanConnectionService] and adds what is app-specific: reading
/// the user's settings, looking peers up by id, and turning call control
/// messages into [callEvents]. See `docs/transport/overview.md`.
class ConnectionService {
  ///
  /// [audio] plays calls with protocol v2 devices (WebRTC by default);
  /// [legacyAudio] with AirChat 1.0/1.1 (raw PCM). Tests pass fakes.
  ConnectionService(this.lan, {CallMedia? audio, CallMedia? legacyAudio})
    : _audioOverride = audio,
      _legacyAudio = legacyAudio ?? LegacyCallMedia();

  final LanConnectionService lan;
  late final CallMedia _audio =
      _audioOverride ?? WebRtcCallMedia(send: lan.sendAction);
  final CallMedia? _audioOverride;
  final CallMedia _legacyAudio;

  /// The media of the call in progress, if any.
  CallMedia? _active;
  StreamSubscription<CallMediaStatus>? _activeStatus;
  final _callStatus = StreamController<CallMediaStatus?>.broadcast();
  CallMediaStatus? _currentCallStatus;

  /// The media status of the current call; null when there is none.
  Stream<CallMediaStatus?> get callStatus => _callStatus.stream;
  CallMediaStatus? get currentCallStatus => _currentCallStatus;

  void _setCallStatus(CallMediaStatus? status) {
    if (status == _currentCallStatus) return;
    _currentCallStatus = status;
    _callStatus.add(status);
  }

  /// The id of the current call per peer: the invite's id, shared by both
  /// sides and used to match `call_signal`s.
  final Map<String, String> _callIds = {};

  /// Peers whose current call is a video call.
  final Set<String> _videoCalls = {};

  /// Whether this device sends its camera in the current call.
  bool _sendCamera = false;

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
    String fileName, {
    String? fileType,
    String? caption,
  }) async => lan.sendFile(
    id,
    _connected(userId),
    filePath,
    fileName: fileName,
    fileType: fileType,
    caption: caption,
  );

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

  /// Call signalling. Invite, accept, reject and end travel as `call`
  /// messages every version understands; WebRTC offer, answer and ICE
  /// candidates as `call_signal` messages (v2 only, protocol 4.8).
  ///
  /// `{type, from, id}` with type `call_invite`, `call_outgoing`,
  /// `call_accept`, `call_accept_incoming`, `call_reject` or `call_end`.
  /// Invites (both directions) also carry `video`.
  Stream<Map<String, dynamic>> get callEvents => _callEvents.stream;

  /// Turns incoming call control messages into [callEvents]. Calling it
  /// again does nothing.
  void listenForCallEvents() {
    _callSignalSub ??= messageEvents.listen((event) async {
      final msg = event['message'] as String?;
      final from = event['from'] as String?;
      final id = event['timestamp'] as String?;
      if (from == null) return;
      if (event['type'] == 'call_signal') {
        await _audio.onSignal(from, event);
        return;
      }
      switch (msg) {
        case '__CALL_INVITE__':
          if (id != null) _callIds[from] = id;
          // Video only between v2 devices: older ones never send the flag,
          // and the old audio path can't carry it anyway.
          final video = event['video'] == true && callsEncryptedWith(from);
          if (video) {
            _videoCalls.add(from);
          } else {
            _videoCalls.remove(from);
          }
          _callEvents.add({
            'type': 'call_invite',
            'from': from,
            'id': id,
            'video': video,
          });
        case '__CALL_ACCEPT__':
          _callEvents.add({'type': 'call_accept', 'from': from, 'id': id});
          await _startAudio(from, initiator: true);
        case '__CALL_REJECT__':
          _callIds.remove(from);
          _videoCalls.remove(from);
          _callEvents.add({'type': 'call_reject', 'from': from, 'id': id});
        case '__CALL_END__':
          _callIds.remove(from);
          _videoCalls.remove(from);
          await endCallAudio();
          _callEvents.add({'type': 'call_end', 'from': from, 'id': id});
      }
    });
  }

  /// Calls [userId]. A [video] call falls back to voice with a 1.0/1.1
  /// device; the `call_outgoing` event says which it became.
  Future<void> sendCallInvite(
    String userId,
    String id, {
    bool video = false,
  }) async {
    _callIds[userId] = id;
    final asVideo = video && callsEncryptedWith(userId);
    if (asVideo) {
      _videoCalls.add(userId);
    } else {
      _videoCalls.remove(userId);
    }
    _sendCamera = asVideo;
    await sendMessage(
      id,
      userId,
      '__CALL_INVITE__',
      'call',
      extra: asVideo ? const {'video': true} : null,
    );
    _callEvents.add({
      'type': 'call_outgoing',
      'from': userId,
      'id': id,
      'video': asVideo,
    });
  }

  /// Answers [userId]'s call. For a video call, [camera] false answers
  /// without sending this device's camera (the other side's is still
  /// shown).
  Future<void> sendCallAccept(String userId, {bool camera = true}) async {
    final id = DateTime.now().toIso8601String();
    _sendCamera = camera && _videoCalls.contains(userId);
    // Ready for the caller's offer before it is asked to send one.
    await _startAudio(userId, initiator: false);
    await sendMessage(id, userId, '__CALL_ACCEPT__', 'call');
    _callEvents.add({'type': 'call_accept_incoming', 'from': userId, 'id': id});
  }

  Future<void> sendCallReject(String userId) => sendMessage(
    DateTime.now().toIso8601String(),
    userId,
    '__CALL_REJECT__',
    'call',
  );

  Future<void> sendCallEnd(String userId, String id) {
    _callIds.remove(userId);
    _videoCalls.remove(userId);
    return sendMessage(id, userId, '__CALL_END__', 'call');
  }

  /// Ends the audio of the current call.
  Future<void> endCallAudio() async {
    final active = _active;
    _active = null;
    await _activeStatus?.cancel();
    _activeStatus = null;
    _setCallStatus(null);
    await active?.stop();
  }

  /// Mutes or unmutes the microphone in the current call.
  Future<void> setCallMuted(bool muted) async => _active?.setMuted(muted);

  /// Switches between earpiece and loudspeaker (phones).
  Future<void> setCallSpeaker(bool on) async => _active?.setSpeaker(on);

  /// Turns this device's camera on or off in a video call.
  Future<void> setCallCamera(bool on) async => _active?.setCamera(on);

  /// Front to back camera (phones).
  Future<void> switchCallCamera() async => _active?.switchCamera();

  /// This device's camera in the current call, for the self view.
  MediaStream? get callLocalStream => _active?.localStream;

  /// The other side's media in the current call, for the video view.
  MediaStream? get callRemoteStream => _active?.remoteStream;

  /// Whether calls with [userId] use WebRTC (encrypted) rather than the
  /// 1.0/1.1 raw audio.
  bool callsEncryptedWith(String userId) => (protocolOf(userId) ?? 0) >= 2;

  Future<void> _startAudio(String userId, {required bool initiator}) async {
    final peer = _find(lan.connectedPeers, userId);
    if (peer == null) return;
    await endCallAudio();
    final encrypted = callsEncryptedWith(userId);
    final video = encrypted && _videoCalls.contains(userId);
    final media = encrypted ? _audio : _legacyAudio;
    _active = media;
    _setCallStatus(
      CallMediaStatus.connecting(encrypted: encrypted, video: video),
    );
    _activeStatus = media.status.listen(_setCallStatus);
    try {
      await media.start(
        CallMediaStart(
          peerId: userId,
          peerIp: peer.ip,
          callId: _callIds[userId] ?? 'call-$userId',
          initiator: initiator,
          video: video,
          camera: _sendCamera,
        ),
      );
    } catch (e) {
      // No microphone, permission refused, or WebRTC failed: the call
      // stays connected without audio; the UI can offer to hang up.
      log('Call audio with $userId failed to start: $e');
      _active = null;
      await _activeStatus?.cancel();
      _activeStatus = null;
      _setCallStatus(
        CallMediaStatus(
          link: CallLink.failed,
          encrypted: encrypted,
          video: video,
          error: _describeMediaError(e),
        ),
      );
      _callEvents.add({
        'type': 'call_media_failed',
        'from': userId,
        'error': '$e',
      });
    }
  }

  // ---------------------------------------------------------------------------

  static String _describeMediaError(Object e) {
    final text = '$e';
    if (text.contains('permission')) {
      return 'Microphone access is turned off for AirChat';
    }
    return 'Could not start the call audio';
  }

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
