import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/transport/calls/call_status.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

/// One ICE candidate, as it travels in a `call_signal`.
class RtcCandidate {
  const RtcCandidate(this.candidate, this.sdpMid, this.sdpMLineIndex);

  final String candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;

  Map<String, Object?> toJson() => {
    'candidate': candidate,
    'sdpMid': sdpMid,
    'sdpMLineIndex': sdpMLineIndex,
  };

  /// Null if [m] isn't a well-formed candidate (it comes from the network).
  static RtcCandidate? tryParse(Map<String, dynamic> m) {
    final c = m['candidate'];
    final mid = m['sdpMid'];
    final index = m['sdpMLineIndex'];
    if (c is! String || c.isEmpty || c.length > 1024) return null;
    if (mid != null && (mid is! String || mid.length > 64)) return null;
    if (index != null && index is! int) return null;
    return RtcCandidate(c, mid as String?, index as int?);
  }
}

/// Whether the media path is up.
enum RtcLinkState { connecting, connected, disconnected, failed, closed }

/// The part of WebRTC a call needs: one peer connection with audio and,
/// for video calls, video. An interface so the call logic
/// ([WebRtcCallMedia]) can be tested without native code.
abstract interface class RtcSession {
  /// Creates the offer and sets it as the local description; returns SDP.
  Future<String> createOffer();

  /// Sets the remote offer, answers it and sets the answer locally; returns
  /// the answer's SDP.
  Future<String> answer(String offerSdp);

  /// Sets the remote answer.
  Future<void> acceptAnswer(String answerSdp);

  /// Starts an ICE restart: a new offer with fresh ICE credentials, set
  /// as the local description; returns its SDP. Used to bring a call back
  /// after the network dropped or an address changed. The other side
  /// answers it with [answer].
  Future<String> restartOffer();

  Future<void> addCandidate(RtcCandidate candidate);

  /// Local ICE candidates, as they are found.
  Stream<RtcCandidate> get candidates;

  Stream<RtcLinkState> get linkState;

  Future<void> setMuted(bool muted);

  /// Whether this device is sending video: false for voice calls and when
  /// no camera could be opened.
  bool get hasCamera;

  /// Turns the camera track on or off (the other side then gets black
  /// frames, so it is also told with a `camera` signal).
  Future<void> setCameraEnabled(bool on);

  /// Front to back camera and back (phones).
  Future<void> switchCamera();

  /// This device's camera, for the self view. Null without a camera.
  MediaStream? get localStream;

  /// The other side's media, once its first track arrives.
  Stream<MediaStream> get remoteStreams;

  /// Current round-trip time and packet counters.
  Future<RtcStats> stats();

  Future<void> close();
}

/// [video]: negotiate video. [camera]: also send this device's camera.
typedef RtcSessionFactory =
    Future<RtcSession> Function({required bool video, required bool camera});

/// [RtcSession] over `flutter_webrtc`: microphone (and camera for video
/// calls) in, the peer's media out, DTLS-SRTP encrypted.
///
/// No STUN or TURN servers: both devices are on the same network, so host
/// candidates are enough and nothing leaves the LAN.
class FlutterRtcSession implements RtcSession {
  FlutterRtcSession._(this._pc, this._mic, {required this.video});

  final RTCPeerConnection _pc;
  final MediaStream _mic;
  final bool video;
  final _candidates = StreamController<RtcCandidate>.broadcast();
  final _state = StreamController<RtcLinkState>.broadcast();
  final _remote = StreamController<MediaStream>.broadcast();

  static const _audio = {
    'echoCancellation': true,
    'noiseSuppression': true,
    'autoGainControl': true,
  };

  /// 720p at up to 30 fps from the front camera: plenty on a LAN, and
  /// WebRTC lowers it by itself when the network or CPU can't keep up.
  static const _camera = {
    'facingMode': 'user',
    'width': {'ideal': 1280},
    'height': {'ideal': 720},
    'frameRate': {'ideal': 30},
  };

  static Future<RtcSession> create({
    required bool video,
    required bool camera,
  }) async {
    final mobile = Platform.isAndroid || Platform.isIOS;
    if (mobile) {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        throw StateError('Microphone permission not granted');
      }
    }
    var cameraAllowed = video && camera;
    if (cameraAllowed && mobile) {
      cameraAllowed = (await Permission.camera.request()).isGranted;
    }
    MediaStream? local;
    if (cameraAllowed) {
      try {
        local = await navigator.mediaDevices.getUserMedia({
          'audio': _audio,
          'video': _camera,
        });
      } catch (e) {
        // No camera, or it is busy: carry on with voice and still show the
        // other side's video.
        log('Opening the camera failed, continuing without it: $e');
      }
    }
    local ??= await navigator.mediaDevices.getUserMedia({
      'audio': _audio,
      'video': false,
    });
    final pc = await createPeerConnection({
      'iceServers': <Object>[],
      'sdpSemantics': 'unified-plan',
    });
    final session = FlutterRtcSession._(pc, local, video: video);
    pc
      ..onTrack = (event) {
        if (event.streams.isNotEmpty) session._remote.add(event.streams.first);
      }
      ..onIceCandidate = (c) {
        final value = c.candidate;
        if (value != null && value.isNotEmpty) {
          session._candidates.add(
            RtcCandidate(value, c.sdpMid, c.sdpMLineIndex),
          );
        }
      }
      ..onConnectionState = (s) => session._state.add(switch (s) {
        RTCPeerConnectionState.RTCPeerConnectionStateConnected =>
          RtcLinkState.connected,
        RTCPeerConnectionState.RTCPeerConnectionStateDisconnected =>
          RtcLinkState.disconnected,
        RTCPeerConnectionState.RTCPeerConnectionStateFailed =>
          RtcLinkState.failed,
        RTCPeerConnectionState.RTCPeerConnectionStateClosed =>
          RtcLinkState.closed,
        _ => RtcLinkState.connecting,
      });
    for (final track in local.getTracks()) {
      await pc.addTrack(track, local);
    }
    return session;
  }

  @override
  Stream<RtcCandidate> get candidates => _candidates.stream;

  @override
  bool get hasCamera => _mic.getVideoTracks().isNotEmpty;

  @override
  MediaStream? get localStream => hasCamera ? _mic : null;

  @override
  Stream<MediaStream> get remoteStreams => _remote.stream;

  @override
  Future<void> setCameraEnabled(bool on) async {
    for (final track in _mic.getVideoTracks()) {
      track.enabled = on;
    }
  }

  @override
  Future<void> switchCamera() async {
    final tracks = _mic.getVideoTracks();
    if (tracks.isNotEmpty) await Helper.switchCamera(tracks.first);
  }

  @override
  Stream<RtcLinkState> get linkState => _state.stream;

  @override
  Future<String> createOffer() async {
    if (video && !hasCamera) {
      // Still receive the other side's camera. Only the caller adds this:
      // on the answering side the offer's video line is matched by itself.
      await _pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
    }
    final offer = await _pc.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': video,
    });
    await _pc.setLocalDescription(offer);
    return offer.sdp!;
  }

  @override
  Future<String> answer(String offerSdp) async {
    await _pc.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
    final answer = await _pc.createAnswer();
    await _pc.setLocalDescription(answer);
    return answer.sdp!;
  }

  @override
  Future<void> acceptAnswer(String answerSdp) =>
      _pc.setRemoteDescription(RTCSessionDescription(answerSdp, 'answer'));

  @override
  Future<String> restartOffer() async {
    await _pc.restartIce();
    final offer = await _pc.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': video,
    });
    await _pc.setLocalDescription(offer);
    return offer.sdp!;
  }

  @override
  Future<void> addCandidate(RtcCandidate c) =>
      _pc.addCandidate(RTCIceCandidate(c.candidate, c.sdpMid, c.sdpMLineIndex));

  @override
  Future<RtcStats> stats() async {
    final reports = await _pc.getStats();
    return RtcStats.parse([
      for (final r in reports) {...r.values, 'type': r.type},
    ]);
  }

  @override
  Future<void> setMuted(bool muted) async {
    for (final track in _mic.getAudioTracks()) {
      track.enabled = !muted;
    }
  }

  @override
  Future<void> close() async {
    for (final track in _mic.getTracks()) {
      await track.stop();
    }
    await _mic.dispose();
    await _pc.close();
    await _pc.dispose();
    await _candidates.close();
    await _state.close();
    await _remote.close();
  }
}
