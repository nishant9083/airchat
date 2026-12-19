import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/transport/calls/call_status.dart';
import 'package:airchat/transport/calls/lan_call_service.dart';
import 'package:airchat/transport/calls/rtc_session.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show Helper, MediaStream;

export 'package:airchat/transport/calls/call_status.dart';

/// What a call needs to start its media once both sides agreed to talk.
class CallMediaStart {
  const CallMediaStart({
    required this.peerId,
    required this.peerIp,
    required this.callId,
    required this.initiator,
    this.video = false,
    this.camera = false,
  });

  final String peerId;
  final String peerIp;
  final String callId;

  /// The device that placed the call; it sends the WebRTC offer.
  final bool initiator;

  /// A video call: video is negotiated and the other side's camera shown.
  final bool video;

  /// Send this device's camera (false: answered "without video", or a
  /// voice call).
  final bool camera;
}

/// Sends a `call_signal` to a peer (over the encrypted connection).
typedef SignalSender =
    Future<void> Function(String peerId, Map<String, dynamic> signal);

/// The media of a call. [WebRtcCallMedia] for protocol v2 peers,
/// [LegacyCallMedia] (raw PCM, voice only) for 1.0/1.1 devices.
abstract interface class CallMedia {
  Future<void> start(CallMediaStart call);

  /// A `call_signal` from [peerId]; ignored by media that has no signalling.
  Future<void> onSignal(String peerId, Map<String, dynamic> signal);

  /// The encrypted connection to [peerId] is back (after a drop): a call
  /// whose media path was lost can try to restore it now.
  Future<void> onPeerReconnected(String peerId);

  Future<void> setMuted(bool muted);

  Future<void> setSpeaker(bool on);

  /// Turns this device's camera on or off in a video call.
  Future<void> setCamera(bool on);

  /// Front to back camera and back (phones).
  Future<void> switchCamera();

  /// This device's camera, for the self view; null without one.
  MediaStream? get localStream;

  /// The other side's media, for the video view; null until it arrives.
  MediaStream? get remoteStream;

  Future<void> stop();

  /// The current call's media status; see [CallMediaStatus].
  Stream<CallMediaStatus> get status;
}

/// Raw, unencrypted PCM over UDP port 5555: what AirChat 1.0/1.1 speak.
/// Kept only to call devices that haven't updated.
class LegacyCallMedia implements CallMedia {
  final _status = StreamController<CallMediaStatus>.broadcast();

  /// Created on first use: it opens the recorder and player.
  late final LanCallService _audio = LanCallService();

  @override
  Stream<CallMediaStatus> get status => _status.stream;

  @override
  Future<void> start(CallMediaStart call) async {
    await _audio.startBidirectionalCall(call.peerIp);
    // Fire and forget UDP: "connected" as soon as it sends.
    _status.add(
      const CallMediaStatus(link: CallLink.connected, encrypted: false),
    );
  }

  @override
  Future<void> onSignal(String peerId, Map<String, dynamic> signal) async {}

  @override
  Future<void> onPeerReconnected(String peerId) async {}

  @override
  Future<void> setMuted(bool muted) async => _audio.setMuted(muted);

  @override
  Future<void> setSpeaker(bool on) => _audio.setSpeakerMode(on);

  @override
  Future<void> setCamera(bool on) async {}

  @override
  Future<void> switchCamera() async {}

  @override
  MediaStream? get localStream => null;

  @override
  MediaStream? get remoteStream => null;

  @override
  Future<void> stop() => _audio.endCall();
}

/// A WebRTC call: Opus audio and, for video calls, VP8/H.264 video,
/// DTLS-SRTP encrypted.
///
/// Signalling (offer, answer, ICE candidates) travels as `call_signal`
/// messages over the device's authenticated, encrypted connection, so the
/// DTLS fingerprints in the SDP are bound to the peer's identity key: a
/// device in the middle can't swap them. See docs/features/calls.md and
/// protocol section 4.8.
///
/// One call at a time. Signals for another call id are ignored; signals that
/// arrive before [start] (the offer can overtake the local accept) are kept
/// and replayed. Remote candidates that arrive before the remote description
/// is set are queued.
///
/// In video calls each side tells the other when its camera is on or off
/// with a `camera` signal, so the other screen can show the avatar instead
/// of a frozen or black picture.
///
/// **Recovery.** Once a call has connected, losing the media path (Wi-Fi
/// gone, an address changed) is shown as reconnecting, never as failed:
/// every [restartInterval], and as soon as the encrypted connection to the
/// peer is back ([onPeerReconnected]), the caller sends an ICE-restart
/// offer (`restart: true`) and the other side answers it; the side that
/// didn't place the call asks for one with a `restart` signal. Whether to
/// give up is the call layer's decision (see `CallStateProvider`).
class WebRtcCallMedia implements CallMedia {
  WebRtcCallMedia({
    required this.send,
    RtcSessionFactory? createSession,
    Future<void> Function(bool on)? setSpeakerphone,
    this.statsInterval = const Duration(seconds: 2),
    this.restartInterval = const Duration(seconds: 5),
  }) : _createSession = createSession ?? FlutterRtcSession.create,
       _setSpeakerphone = setSpeakerphone ?? _platformSpeaker;

  /// How often a lost call tries to restore its media path.
  final Duration restartInterval;
  Timer? _restartTimer;

  /// This device placed the call (and so sends the restart offers).
  bool _initiator = false;

  /// The media path was up at least once in this call.
  bool _everConnected = false;

  /// A restart offer was sent and its answer is awaited.
  bool _restarting = false;

  /// How often call quality is measured while connected.
  final Duration statsInterval;
  Timer? _statsTimer;
  RtcStats? _lastStats;
  CallMediaStatus? _current;
  final _status = StreamController<CallMediaStatus>.broadcast();

  @override
  Stream<CallMediaStatus> get status => _status.stream;

  void _emit(CallMediaStatus s) {
    if (s == _current) return;
    _current = s;
    _status.add(s);
  }

  void _onLink(RtcLinkState state) {
    final current =
        _current ?? const CallMediaStatus.connecting(encrypted: true);
    switch (state) {
      case RtcLinkState.connected:
        _everConnected = true;
        _restarting = false;
        _restartTimer?.cancel();
        _restartTimer = null;
        _emit(current.copyWith(link: CallLink.connected));
        _startStats();
      case RtcLinkState.disconnected:
        _emit(current.copyWith(link: CallLink.reconnecting));
        // WebRTC often recovers a short blip by itself; restart if not.
        if (_everConnected) _keepRestarting();
      case RtcLinkState.failed:
        _statsTimer?.cancel();
        _statsTimer = null;
        if (_everConnected) {
          // Not the end: keep trying until the call gives up.
          _emit(current.copyWith(link: CallLink.reconnecting));
          _keepRestarting();
          unawaited(_tryRestart());
        } else {
          _emit(
            current.copyWith(
              link: CallLink.failed,
              error: 'Could not connect the call to the other device',
            ),
          );
        }
      case RtcLinkState.connecting || RtcLinkState.closed:
        break;
    }
  }

  void _keepRestarting() {
    _restartTimer ??= Timer.periodic(
      restartInterval,
      (_) => unawaited(_tryRestart()),
    );
  }

  /// One attempt to restore the media path: the caller sends a restart
  /// offer, the other side asks the caller for one. Failures (the
  /// connection to the peer is down too) are left to the next attempt.
  /// [asked]: the other side asked for it, so restart even if this side
  /// still sees the path as up.
  Future<void> _tryRestart({bool asked = false}) async {
    final session = _session;
    if (session == null || !_everConnected) return;
    if (!asked && _current?.link == CallLink.connected) return;
    try {
      if (_initiator) {
        final sdp = await session.restartOffer();
        _restarting = true;
        await _signal({'kind': 'offer', 'sdp': sdp, 'restart': true});
      } else {
        await _signal({'kind': 'restart'});
      }
    } catch (e) {
      log('Restoring the call failed for now: $e');
    }
  }

  @override
  Future<void> onPeerReconnected(String peerId) async {
    if (peerId != _peerId) return;
    await _tryRestart();
  }

  void _startStats() {
    _statsTimer ??= Timer.periodic(statsInterval, (_) async {
      final session = _session;
      if (session == null) return;
      try {
        final now = await session.stats();
        final quality = callQualityOf(now, _lastStats);
        _lastStats = now;
        final current = _current;
        if (current != null && current.link == CallLink.connected) {
          _emit(current.copyWith(quality: quality));
        }
      } catch (e) {
        log('Reading call stats failed: $e');
      }
    });
  }

  final SignalSender send;
  final RtcSessionFactory _createSession;
  final Future<void> Function(bool on) _setSpeakerphone;

  /// Signals buffered before [start], by call id. Bounded: a peer can't
  /// make us store unlimited data.
  final Map<String, List<Map<String, dynamic>>> _early = {};
  static const maxEarlySignals = 64;

  String? _callId;
  String? _peerId;
  RtcSession? _session;
  Completer<void>? _ready;
  bool _remoteSet = false;
  final List<RtcCandidate> _pendingCandidates = [];
  final List<StreamSubscription<Object?>> _subs = [];
  final _link = StreamController<RtcLinkState>.broadcast();

  /// The media path's state, for the call screen.
  Stream<RtcLinkState> get linkState => _link.stream;

  /// Loudspeaker on, or off to the earpiece, preferring a Bluetooth or
  /// wired headset when one is connected.
  static Future<void> _platformSpeaker(bool on) async {
    if (Platform.isAndroid || Platform.isIOS) {
      await (on
          ? Helper.setSpeakerphoneOn(true)
          : Helper.setSpeakerphoneOnButPreferBluetooth());
    }
  }

  @override
  Future<void> start(CallMediaStart call) async {
    if (_callId != null) await stop();
    _callId = call.callId;
    _peerId = call.peerId;
    _initiator = call.initiator;
    _emit(CallMediaStatus.connecting(encrypted: true, video: call.video));
    final ready = _ready = Completer<void>();
    try {
      final session = _session = await _createSession(
        video: call.video,
        camera: call.video && call.camera,
      );
      if (call.video) {
        _emit(
          _current!.copyWith(
            localCamera: session.hasCamera,
            cameraAvailable: session.hasCamera,
            remoteCamera: true,
          ),
        );
        // A video call is held away from the ear.
        await _setSpeakerphone(true);
        if (!session.hasCamera) await _signal({'kind': 'camera', 'on': false});
      }
      _subs
        ..add(
          session.remoteStreams.listen((stream) {
            _remoteStream = stream;
            final current = _current;
            if (current != null && current.video) {
              _emit(current.copyWith(remoteVideo: true));
            }
          }),
        )
        ..add(
          session.candidates.listen(
            (c) => unawaited(
              _signal({'kind': 'ice', ...c.toJson()}).catchError(
                (Object e) => log('Sending ICE candidate failed: $e'),
              ),
            ),
          ),
        )
        ..add(
          session.linkState.listen((s) {
            _link.add(s);
            _onLink(s);
          }),
        );
      if (call.initiator) {
        final sdp = await session.createOffer();
        await _signal({'kind': 'offer', 'sdp': sdp});
      }
      ready.complete();
    } catch (e) {
      ready.completeError(e);
      ready.future.ignore();
      await stop();
      rethrow;
    }
    for (final signal
        in _early.remove(call.callId) ?? const <Map<String, dynamic>>[]) {
      await onSignal(call.peerId, signal);
    }
    _early.clear();
  }

  @override
  Future<void> onSignal(String peerId, Map<String, dynamic> signal) async {
    final callId = signal['call'];
    if (callId is! String) return;
    if (callId != _callId) {
      // Not started yet: keep it for start(), within limits.
      final list = _early.putIfAbsent(callId, () => []);
      if (_early.length > 4) _early.remove(_early.keys.first);
      final kind = signal['kind'];
      if (kind == 'offer' || kind == 'answer') {
        // Always kept (once), ahead of candidates, so a flood of
        // candidates can't push the description out.
        if (!list.any((s) => s['kind'] == kind)) list.insert(0, signal);
      } else if (list.length < maxEarlySignals) {
        list.add(signal);
      }
      return;
    }
    if (peerId != _peerId) return;
    await _ready?.future;
    final session = _session;
    if (session == null) return;
    switch (signal['kind']) {
      case 'offer':
        final sdp = signal['sdp'];
        if (sdp is! String) return;
        if (_remoteSet) {
          // Only the caller restarts; a second plain offer is ignored.
          if (signal['restart'] != true || _initiator) return;
          try {
            final answer = await session.answer(sdp);
            await _signal({'kind': 'answer', 'sdp': answer, 'restart': true});
          } catch (e) {
            log('Answering a call restart failed: $e');
          }
          return;
        }
        final answer = await session.answer(sdp);
        await _remoteReady();
        await _signal({'kind': 'answer', 'sdp': answer});
      case 'answer':
        final sdp = signal['sdp'];
        if (sdp is! String) return;
        if (_remoteSet) {
          if (signal['restart'] != true || !_restarting) return;
          try {
            await session.acceptAnswer(sdp);
            _restarting = false;
          } catch (e) {
            // An answer to an older restart offer: the next one will do.
            log('Accepting a call restart failed: $e');
          }
          return;
        }
        await session.acceptAnswer(sdp);
        await _remoteReady();
      case 'restart':
        // The other side lost the call and asks this (calling) side to
        // restart it.
        if (_initiator) await _tryRestart(asked: true);
      case 'camera':
        final on = signal['on'];
        final current = _current;
        if (on is! bool || current == null || !current.video) return;
        _emit(current.copyWith(remoteCamera: on));
      case 'ice':
        final c = RtcCandidate.tryParse(signal);
        if (c == null) return;
        if (_remoteSet) {
          await session.addCandidate(c);
        } else if (_pendingCandidates.length < maxEarlySignals) {
          _pendingCandidates.add(c);
        }
    }
  }

  Future<void> _remoteReady() async {
    _remoteSet = true;
    final session = _session!;
    for (final c in _pendingCandidates) {
      await session.addCandidate(c);
    }
    _pendingCandidates.clear();
  }

  Future<void> _signal(Map<String, dynamic> body) =>
      send(_peerId!, {'type': 'call_signal', 'call': _callId, ...body});

  @override
  Future<void> setMuted(bool muted) async => _session?.setMuted(muted);

  @override
  Future<void> setSpeaker(bool on) => _setSpeakerphone(on);

  MediaStream? _remoteStream;

  @override
  MediaStream? get localStream => _session?.localStream;

  @override
  MediaStream? get remoteStream => _remoteStream;

  @override
  Future<void> setCamera(bool on) async {
    final session = _session;
    final current = _current;
    if (session == null || current == null || !session.hasCamera) return;
    await session.setCameraEnabled(on);
    _emit(current.copyWith(localCamera: on));
    await _signal({'kind': 'camera', 'on': on});
  }

  @override
  Future<void> switchCamera() async => _session?.switchCamera();

  /// Ends any call and releases the state streams.
  Future<void> dispose() async {
    await stop();
    await _link.close();
    await _status.close();
  }

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _statsTimer?.cancel();
    _statsTimer = null;
    _restartTimer?.cancel();
    _restartTimer = null;
    _everConnected = false;
    _restarting = false;
    _initiator = false;
    _lastStats = null;
    _current = null;
    _remoteStream = null;
    final session = _session;
    _session = null;
    _callId = null;
    _peerId = null;
    _ready = null;
    _remoteSet = false;
    _pendingCandidates.clear();
    if (session != null) {
      try {
        await session.close();
      } catch (e) {
        log('Closing the call session failed: $e');
      }
    }
  }
}
