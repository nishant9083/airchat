import 'dart:async';
import 'dart:developer';

import 'package:airchat/data/providers.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

enum CallState { idle, calling, ringing, inCall, ended }

final callStateProvider = ChangeNotifierProvider<CallStateProvider>(
  (ref) => CallStateProvider(
    connection: ref.watch(connectionServiceProvider),
    recordCall:
        (peerId, {required id, required outgoing, duration, video = false}) =>
            ref
                .read(chatServiceProvider)
                .recordCall(
                  peerId,
                  id: id,
                  outgoing: outgoing,
                  duration: duration,
                  video: video,
                  peerName: ref
                      .read(connectionServiceProvider)
                      .peerName(peerId),
                ),
  ),
);

/// Stores a finished call in the call log (see `ChatService.recordCall`).
typedef CallRecorder =
    Future<void> Function(
      String peerId, {
      required String id,
      required bool outgoing,
      String? duration,
      bool video,
    });

class CallStateProvider extends ChangeNotifier {
  CallStateProvider({
    ConnectionService? connection,
    CallRecorder? recordCall,
    this.ringTimeout = const Duration(seconds: 60),
    this.reconnectTimeout = const Duration(seconds: 60),
    this.ringtones = true,
  }) : _connection = connection,
       _recordCall = recordCall ?? _noRecord;

  /// Plays the ringing and calling tones (off in tests: no audio plugin).
  final bool ringtones;

  /// How long a call rings (out or in) before it counts as unanswered.
  final Duration ringTimeout;

  /// How long a call that lost its connection keeps trying to come back
  /// before it ends on its own.
  final Duration reconnectTimeout;

  /// Why the last call ended, when it wasn't someone hanging up (shown
  /// with "Call ended"). Cleared when the next call starts.
  String? endReason;

  /// Runs while a connected call is reconnecting; ends it when it fires.
  Timer? _lostTimer;

  /// The current call's media was connected at least once.
  bool _mediaConnected = false;

  /// Null in tests that only exercise state changes.
  final ConnectionService? _connection;

  final CallRecorder _recordCall;

  static Future<void> _noRecord(
    String _, {
    required String id,
    required bool outgoing,
    String? duration,
    bool video = false,
  }) async {}

  /// Adds the current call to the call log, with its duration if it was
  /// answered. Does nothing when no call is active (e.g. a late end event).
  Future<void> recordCallLog() async {
    final peerId = currentCallUserId;
    final id = callId;
    final direction = callDirection;
    if (peerId == null || id == null || direction == null) return;
    await _recordCall(
      peerId,
      id: id,
      outgoing: direction == 'Outgoing',
      duration: callState == CallState.inCall ? formattedCallDuration : null,
      video: isVideo,
    );
  }

  String? currentCallUserId;
  String? callId;
  CallState callState = CallState.idle;
  DateTime? callStartTime;
  String? callDirection;
  bool isMuted = false;
  bool isSpeaker = false;
  bool isCallingScreenOpen = false;

  /// A video call (agreed with a v2 device; voice with older ones).
  bool isVideo = false;

  /// This device is sending its camera.
  bool get cameraOn => media?.localCamera ?? false;

  /// The media of the current call: link, encryption, quality, error.
  /// Null before the audio starts and after the call.
  CallMediaStatus? media;

  void setMedia(CallMediaStatus? status) {
    if (status == media) return;
    media = status;
    _watchConnection(status);
    notifyListeners();
  }

  /// Starts the give-up countdown when a call that was connected loses
  /// its connection, and stops it when the call is back.
  void _watchConnection(CallMediaStatus? status) {
    if (callState != CallState.inCall || status == null) return;
    switch (status.link) {
      case CallLink.connected:
        _mediaConnected = true;
        _lostTimer?.cancel();
        _lostTimer = null;
      case CallLink.reconnecting || CallLink.failed:
        if (_mediaConnected) {
          _lostTimer ??= Timer(reconnectTimeout, () => unawaited(_giveUp()));
        }
      case CallLink.connecting:
        break;
    }
  }

  /// The call didn't come back in time: end it on both sides.
  Future<void> _giveUp() async {
    _lostTimer = null;
    if (callState != CallState.inCall || media?.link == CallLink.connected) {
      return;
    }
    final peerId = currentCallUserId;
    final id = callId;
    try {
      await recordCallLog();
      endCall(reason: 'Call ended: connection lost');
      // Queued if the other side is unreachable (see sendCallEnd).
      if (peerId != null && id != null) {
        await _connection?.sendCallEnd(peerId, id);
      }
    } catch (e) {
      log('Ending the lost call with $peerId: $e');
    } finally {
      await _connection?.endCallAudio();
    }
  }

  Timer? _callTimeoutTimer; // Added for call timeout timer
  /// Created on first use, so tests without tones never load the plugin.
  late final AudioPlayer _ringtonePlayer = AudioPlayer();
  bool _ringtoneUsed = false;

  AudioPlayer? get _tones {
    if (!ringtones) return null;
    _ringtoneUsed = true;
    return _ringtonePlayer;
  }

  void setCallingScreen(bool state) {
    isCallingScreenOpen = state;
    notifyListeners();
  }

  void startOutgoingCall(String userId, String id, {bool video = false}) {
    isCallingScreenOpen = true;
    isVideo = video;
    isSpeaker = video;
    currentCallUserId = userId;
    callId = id;
    callDirection = 'Outgoing';
    callState = CallState.calling;
    callStartTime = DateTime.now();
    isMuted = false;
    _newCall();
    _playCallingRingtone();
    notifyListeners();
    _callTimeoutTimer?.cancel(); // Cancel any previous timer
    _callTimeoutTimer = Timer(ringTimeout, () async {
      // If call is still not accepted, end it
      if (callState == CallState.calling) {
        await endCallDueToTimeout();
        await _stopRingtone();
      }
    });
  }

  void _newCall() {
    endReason = null;
    _mediaConnected = false;
    _lostTimer?.cancel();
    _lostTimer = null;
  }

  void receiveIncomingCall(String userId, String id, {bool video = false}) {
    isCallingScreenOpen = false;
    isVideo = video;
    isSpeaker = false;
    callId = id;
    callDirection = 'Incoming';
    currentCallUserId = userId;
    callState = CallState.ringing;
    callStartTime = null;
    isMuted = false;
    _newCall();
    _playIncomingRingtone();
    notifyListeners();
    // Unanswered: stop ringing and log it as missed. The caller's own
    // timeout ends its side; if its "ended" got lost, this still stops.
    _callTimeoutTimer?.cancel();
    _callTimeoutTimer = Timer(ringTimeout, () async {
      if (callState != CallState.ringing || callId != id) return;
      await recordCallLog();
      endCall(reason: 'Missed call');
      await _connection?.endCallAudio();
    });
  }

  void acceptCall() {
    isCallingScreenOpen = true;
    // Video calls start on the loudspeaker (WebRtcCallMedia routes it).
    if (isVideo) isSpeaker = true;
    callState = CallState.inCall;
    callStartTime = DateTime.now();
    notifyListeners();
    _callTimeoutTimer?.cancel();
    _callTimeoutTimer = null;
    _stopRingtone();
  }

  /// Ends the call here (the other side is told by whoever calls this).
  /// [reason] is shown with "Call ended" when it wasn't a hang-up.
  void endCall({String? reason}) {
    final peerId = currentCallUserId;
    if (peerId != null) _connection?.releaseCall(peerId);
    endReason = reason;
    _lostTimer?.cancel();
    _lostTimer = null;
    _mediaConnected = false;
    isCallingScreenOpen = false;
    media = null;
    isSpeaker = false;
    isVideo = false;
    callState = CallState.ended;
    callStartTime = null;
    callDirection = null;
    notifyListeners();
    _callTimeoutTimer?.cancel();
    _callTimeoutTimer = null;
    final endedId = callId;
    Future<void>.delayed(const Duration(seconds: 2), () {
      // A new call may have started meanwhile.
      if (callState != CallState.ended || callId != endedId) return;
      callState = CallState.idle;
      currentCallUserId = null;
      callId = null;
      notifyListeners();
    });
    _stopRingtone();
  }

  /// Mutes or unmutes the microphone of the current call.
  Future<void> setMuted(bool value) async {
    isMuted = value;
    notifyListeners();
    await _connection?.setCallMuted(value);
  }

  /// Loudspeaker on or off (earpiece, or a headset when connected).
  Future<void> setSpeaker(bool value) async {
    isSpeaker = value;
    notifyListeners();
    await _connection?.setCallSpeaker(value);
  }

  /// Turns this device's camera on or off in a video call.
  Future<void> setCamera(bool on) async => _connection?.setCallCamera(on);

  /// Front to back camera (phones).
  Future<void> switchCamera() async => _connection?.switchCallCamera();

  void reset() {
    media = null;
    isSpeaker = false;
    isVideo = false;
    callState = CallState.idle;
    currentCallUserId = null;
    callId = null;
    callDirection = null;
    callStartTime = null;
    isMuted = false;
    notifyListeners();
  }

  /// Utility to get the current call duration as a [Duration] object.
  Duration get callDuration {
    if (callState == CallState.inCall && callStartTime != null) {
      return DateTime.now().difference(callStartTime!);
    }
    return Duration.zero;
  }

  /// Utility to get the call duration as a formatted string (mm:ss).
  /// The running call time: `0:42`, `12:05`, `1:02:05` (also how it is
  /// stored in the call log).
  String get formattedCallDuration => formatDuration(callDuration);

  /// Nobody answered: ends the call here and tells the other side (later,
  /// if it is unreachable now). The microphone is released either way.
  Future<void> endCallDueToTimeout() async {
    final peerId = currentCallUserId;
    final id = callId;
    try {
      await recordCallLog();
      endCall(reason: 'No answer');
      if (peerId != null && id != null) {
        await _connection?.sendCallEnd(peerId, id);
      }
    } catch (e) {
      log('Ending the unanswered call with $peerId: $e');
    } finally {
      await _connection?.endCallAudio();
    }
  }

  Future<void> _playCallingRingtone() async {
    final player = _tones;
    if (player == null) return;
    try {
      await player.setAsset('assets/ringtone/calling.mp3');
      await player.setLoopMode(LoopMode.one);
      await player.play();
    } catch (e) {
      log('Error playing ringtone: $e');
    }
  }

  Future<void> _playIncomingRingtone() async {
    final player = _tones;
    if (player == null) return;
    try {
      await player.setAsset('assets/ringtone/incoming.mp3');
      await player.setLoopMode(LoopMode.one);
      await player.play();
    } catch (e) {
      log('Error playing incoming ringtone: $e');
    }
  }

  Future<void> _stopRingtone() async {
    if (!_ringtoneUsed) return;
    try {
      await _ringtonePlayer.stop();
    } catch (e) {
      log('Error stopping ringtone: $e');
    }
  }

  @override
  void dispose() {
    _lostTimer?.cancel();
    _callTimeoutTimer?.cancel();
    if (_ringtoneUsed) _ringtonePlayer.dispose();
    super.dispose();
  }
}
