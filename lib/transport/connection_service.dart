import 'dart:async';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/connection_log.dart';
import 'package:airchat/transport/lan/discovery/address_range.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_address_book.dart';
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
  StreamSubscription<String>? _reconnectSub;
  Set<String> _lastConnected = const {};

  /// Peers the chat layer wants a connection to (see [setWanted]).
  final Set<String> _chatWanted = {};

  /// The peer of the call in progress (ringing, calling or talking): kept
  /// connected for as long as the call lasts.
  String? _callPeer;

  /// "Call ended" messages that couldn't be sent because the peer was
  /// unreachable, by peer: delivered when it reconnects, so the other side
  /// never stays stuck in a call. Dropped after [pendingEndLifetime].
  final Map<String, ({String id, DateTime at})> _pendingEnds = {};
  static const pendingEndLifetime = Duration(minutes: 10);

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

  /// Where peers to connect to automatically, and their remembered
  /// addresses, are kept. Call before discovery starts.
  void configureAddressBook(PeerAddressBook book) => lan.addressBook = book;

  /// Whether missing contacts are looked for by probing the blocks they
  /// were last seen in (Settings → Connection).
  static bool get searchKnownRanges =>
      HiveBoxes.settingsBox.get(
            SettingsKeys.searchKnownRanges,
            defaultValue: true,
          )
          as bool;

  /// Starts discovery with the user id, name and port from settings.
  Future<void> startDiscovery() {
    final settings = HiveBoxes.settingsBox;
    lan.autoProbeEnabled = () => searchKnownRanges;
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

  /// Ids of peers a connection is being opened to right now.
  ValueListenable<Set<String>> get connectingPeerIds => lan.connectingPeerIds;

  /// Peers whose last connection came through NAT: only they can connect.
  ValueListenable<Set<String>> get natPeerIds => lan.natPeerIds;

  /// Recent connection events (Settings → Connection log, contact info).
  ConnectionLog get connectionLog => lan.connectionLog;

  /// Whether this device can receive connections.
  ValueListenable<ServerStatus> get serverStatus => lan.serverStatus;

  /// Checks now that other devices can connect to this one, repairing the
  /// server if it stopped answering. See
  /// [LanConnectionService.checkServerNow].
  Future<ServerStatus> checkServerNow() => lan.checkServerNow();

  /// The manual scan running or last run.
  ValueListenable<ScanProgress?> get scan => lan.scan;

  /// Probes every address of [range] ("Scan network range"). See
  /// [LanConnectionService.scanRange].
  Future<void> scanRange(AddressRange range) => lan.scanRange(range);

  void cancelScan() => lan.cancelScan();

  /// The display name a discovered peer announces, if it is on the network.
  String? peerName(String userId) =>
      _find(lan.discoveredPeers.value, userId)?.name;

  /// Connects to [userId] if it has been discovered.
  Future<void> connectToDevice(String userId) async {
    final peer = _find(lan.discoveredPeers.value, userId);
    if (peer != null) await lan.connectToPeer(peer);
  }

  /// Tries [userId] now at its discovered and remembered addresses (the
  /// user pressed *Try now*).
  void connectNow(String userId) => lan.connectNow(userId);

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
  void setWanted(String userId, {required bool wanted}) {
    if (wanted) {
      _chatWanted.add(userId);
    } else {
      _chatWanted.remove(userId);
    }
    _applyWanted(userId);
  }

  /// Wanted while the chat wants it, a call with it is on, or a "call
  /// ended" still has to reach it.
  void _applyWanted(String userId) => lan.setWanted(
    userId,
    wanted:
        _chatWanted.contains(userId) ||
        _callPeer == userId ||
        _pendingEnds.containsKey(userId),
  );

  void _setCallPeer(String userId) {
    final previous = _callPeer;
    _callPeer = userId;
    if (previous != null && previous != userId) _applyWanted(previous);
    _applyWanted(userId);
  }

  /// Forgets the call with [userId] (ids, video, keeping it connected).
  /// Safe to call more than once.
  void releaseCall(String userId) {
    _callIds.remove(userId);
    _videoCalls.remove(userId);
    if (_callPeer == userId) {
      _callPeer = null;
      _applyWanted(userId);
    }
  }

  /// The id of the call with [userId] in progress, if any.
  String? callIdWith(String userId) => _callIds[userId];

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
  ///
  /// Also emits `{type: call_peer_lost, from, id}` when the connection to
  /// the peer of a call drops, and on reconnection delivers a pending
  /// "call ended" and lets the call's media restore itself.
  void listenForCallEvents() {
    if (_callSignalSub == null) {
      _reconnectSub = peerConnected.listen(_onPeerReconnected);
      _lastConnected = lan.connectedPeerIds.value;
      lan.connectedPeerIds.addListener(_onConnectedChanged);
    }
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
          _setCallPeer(from);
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
        case '__CALL_REJECT__' || '__CALL_END__':
          // Matched to the call it ends, so a late one (delivered after a
          // reconnection) can't end a newer call. 1.0/1.1 devices don't
          // send the id.
          final named = event['call'];
          final callId = named is String ? named : id;
          final current = _callIds[from];
          if (current == null) return;
          if (callsEncryptedWith(from) && callId != current) return;
          releaseCall(from);
          if (msg == '__CALL_END__') await endCallAudio();
          _callEvents.add({
            'type': msg == '__CALL_END__' ? 'call_end' : 'call_reject',
            'from': from,
            'id': current,
          });
      }
    });
  }

  /// How long a reconnection is left to settle before a pending "call
  /// ended" is sent: both sides may connect at once, and the duplicate
  /// connection is closed, with anything sent on it.
  Duration reconnectSettle = const Duration(seconds: 1);

  Future<void> _onPeerReconnected(String userId) async {
    if (_callPeer == userId) await _active?.onPeerReconnected(userId);
    final pending = _pendingEnds[userId];
    if (pending == null) return;
    await Future<void>.delayed(reconnectSettle);
    if (_pendingEnds[userId] != pending || !isConnected(userId)) return;
    _pendingEnds.remove(userId);
    if (DateTime.now().difference(pending.at) < pendingEndLifetime) {
      try {
        await _sendEnd(userId, pending.id);
      } catch (e) {
        log('Sending a pending call end to $userId failed: $e');
        _pendingEnds[userId] = pending;
      }
    }
    _applyWanted(userId);
  }

  void _onConnectedChanged() {
    final now = lan.connectedPeerIds.value;
    for (final gone in _lastConnected.difference(now)) {
      final id = _callIds[gone];
      if (id != null) {
        _callEvents.add({'type': 'call_peer_lost', 'from': gone, 'id': id});
      }
    }
    _lastConnected = now;
  }

  /// Calls [userId]. A [video] call falls back to voice with a 1.0/1.1
  /// device; the `call_outgoing` event says which it became.
  Future<void> sendCallInvite(
    String userId,
    String id, {
    bool video = false,
  }) async {
    _callIds[userId] = id;
    _pendingEnds.remove(userId);
    _setCallPeer(userId);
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

  /// Declines [userId]'s call. Never throws: if [userId] is unreachable,
  /// the caller is told the call ended once it reconnects.
  Future<void> sendCallReject(String userId, {String? callId}) async {
    callId ??= _callIds[userId];
    releaseCall(userId);
    try {
      await sendMessage(
        DateTime.now().toIso8601String(),
        userId,
        '__CALL_REJECT__',
        'call',
        extra: callId == null ? null : {'call': callId},
      );
    } catch (e) {
      log('Declining the call from $userId: not delivered now ($e)');
      if (callId != null) _queueEnd(userId, callId);
    }
  }

  /// Tells [userId] the call [id] ended. Never throws: if [userId] is
  /// unreachable, it is told once it reconnects.
  Future<void> sendCallEnd(String userId, String id) async {
    releaseCall(userId);
    try {
      await _sendEnd(userId, id);
    } catch (e) {
      log('Ending the call with $userId: not delivered now ($e)');
      _queueEnd(userId, id);
    }
  }

  /// The message id is the call's id (what 1.0/1.1 devices match on);
  /// `call` says the same for v2 devices.
  Future<void> _sendEnd(String userId, String id) =>
      sendMessage(id, userId, '__CALL_END__', 'call', extra: {'call': id});

  void _queueEnd(String userId, String id) {
    _pendingEnds[userId] = (id: id, at: DateTime.now());
    _applyWanted(userId);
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
    if (_callSignalSub != null) {
      lan.connectedPeerIds.removeListener(_onConnectedChanged);
    }
    await _callSignalSub?.cancel();
    _callSignalSub = null;
    await _reconnectSub?.cancel();
    _reconnectSub = null;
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
