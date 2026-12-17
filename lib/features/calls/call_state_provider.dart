import 'dart:async';
import 'dart:developer';

import 'package:airchat/data/providers.dart';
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
  CallStateProvider({ConnectionService? connection, CallRecorder? recordCall})
    : _connection = connection,
      _recordCall = recordCall ?? _noRecord;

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
    notifyListeners();
  }

  Timer? _callTimeoutTimer; // Added for call timeout timer
  final AudioPlayer _ringtonePlayer = AudioPlayer();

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
    _playCallingRingtone();
    notifyListeners();
    _callTimeoutTimer?.cancel(); // Cancel any previous timer
    _callTimeoutTimer = Timer(Duration(seconds: 60), () async {
      // If call is still not accepted, end it
      if (callState == CallState.calling) {
        await endCallDueToTimeout();
        await _stopRingtone();
      }
    });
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
    _playIncomingRingtone();
    notifyListeners();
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

  void endCall() {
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
    Future<void>.delayed(const Duration(seconds: 2), () {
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
  String get formattedCallDuration {
    final duration = callDuration;
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    return '${twoDigits(duration.inMinutes)}:${twoDigits(duration.inSeconds % 60)}';
  }

  Future<void> endCallDueToTimeout() async {
    // Clean up call state and resources
    await recordCallLog();
    endCall();
    await _connection?.sendCallEnd(currentCallUserId!, callId!);
    await _connection?.endCallAudio();
    notifyListeners();
    // Optionally notify user
    // showSnackbar("Call not answered");
  }

  Future<void> _playCallingRingtone() async {
    try {
      await _ringtonePlayer.setAsset('assets/ringtone/calling.mp3');
      await _ringtonePlayer.setLoopMode(LoopMode.one);
      await _ringtonePlayer.play();
    } catch (e) {
      log('Error playing ringtone: $e');
    }
  }

  Future<void> _playIncomingRingtone() async {
    try {
      await _ringtonePlayer.setAsset('assets/ringtone/incoming.mp3');
      await _ringtonePlayer.setLoopMode(LoopMode.one);
      await _ringtonePlayer.play();
    } catch (e) {
      log('Error playing incoming ringtone: $e');
    }
  }

  Future<void> _stopRingtone() async {
    try {
      await _ringtonePlayer.stop();
    } catch (e) {
      log('Error stopping ringtone: $e');
    }
  }

  @override
  void dispose() {
    _ringtonePlayer.dispose();
    super.dispose();
  }
}
