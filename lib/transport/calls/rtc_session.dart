import 'dart:async';
import 'dart:io';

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

/// The part of WebRTC a call needs: one audio peer connection. An interface
/// so the call logic ([WebRtcCallMedia]) can be tested without native code.
abstract interface class RtcSession {
  /// Creates the offer and sets it as the local description; returns SDP.
  Future<String> createOffer();

  /// Sets the remote offer, answers it and sets the answer locally; returns
  /// the answer's SDP.
  Future<String> answer(String offerSdp);

  /// Sets the remote answer.
  Future<void> acceptAnswer(String answerSdp);

  Future<void> addCandidate(RtcCandidate candidate);

  /// Local ICE candidates, as they are found.
  Stream<RtcCandidate> get candidates;

  Stream<RtcLinkState> get linkState;

  Future<void> setMuted(bool muted);

  /// Current round-trip time and packet counters.
  Future<RtcStats> stats();

  Future<void> close();
}

typedef RtcSessionFactory = Future<RtcSession> Function();

/// [RtcSession] over `flutter_webrtc`: microphone in, peer audio out,
/// DTLS-SRTP encrypted.
///
/// No STUN or TURN servers: both devices are on the same network, so host
/// candidates are enough and nothing leaves the LAN.
class FlutterRtcSession implements RtcSession {
  FlutterRtcSession._(this._pc, this._mic);

  final RTCPeerConnection _pc;
  final MediaStream _mic;
  final _candidates = StreamController<RtcCandidate>.broadcast();
  final _state = StreamController<RtcLinkState>.broadcast();

  static Future<RtcSession> create() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        throw StateError('Microphone permission not granted');
      }
    }
    final mic = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    final pc = await createPeerConnection({
      'iceServers': <Object>[],
      'sdpSemantics': 'unified-plan',
    });
    final session = FlutterRtcSession._(pc, mic);
    pc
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
    for (final track in mic.getAudioTracks()) {
      await pc.addTrack(track, mic);
    }
    return session;
  }

  @override
  Stream<RtcCandidate> get candidates => _candidates.stream;

  @override
  Stream<RtcLinkState> get linkState => _state.stream;

  @override
  Future<String> createOffer() async {
    final offer = await _pc.createOffer({'offerToReceiveAudio': true});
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
  }
}
