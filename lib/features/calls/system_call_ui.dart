import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:uuid/uuid.dart';

/// What the user did in the system call screen.
enum SystemCallActionType { accept, decline, end, mute, unmute }

class SystemCallAction {
  const SystemCallAction(this.type, this.callId);

  final SystemCallActionType type;

  /// AirChat's call id (the invite id), not the system's UUID.
  final String callId;

  @override
  bool operator ==(Object other) =>
      other is SystemCallAction && other.type == type && other.callId == callId;

  @override
  int get hashCode => Object.hash(type, callId);

  @override
  String toString() => 'SystemCallAction($type, $callId)';
}

/// The phone's own call screen: CallKit on iOS, a full-screen incoming call
/// notification on Android. An interface so the call logic
/// ([SystemCallBridge]) can be tested without the platform.
abstract interface class SystemCallUi {
  /// Rings with the system's incoming call screen.
  Future<void> showIncoming({
    required String callId,
    required String name,
    required bool video,
  });

  /// The call was answered (here or in the app).
  Future<void> connected(String callId);

  /// Removes the call from the system UI.
  Future<void> end(String callId);

  /// Keeps the system's mute button in step with the app's.
  Future<void> setMuted(String callId, bool muted);

  Stream<SystemCallAction> get actions;
}

/// Desktop, or the setting turned off: nothing shown, no actions.
class NoSystemCallUi implements SystemCallUi {
  const NoSystemCallUi();

  @override
  Future<void> showIncoming({
    required String callId,
    required String name,
    required bool video,
  }) async {}

  @override
  Future<void> connected(String callId) async {}

  @override
  Future<void> end(String callId) async {}

  @override
  Future<void> setMuted(String callId, bool muted) async {}

  @override
  Stream<SystemCallAction> get actions => const Stream.empty();
}

/// [SystemCallUi] over `flutter_callkit_incoming`.
///
/// The system needs a UUID per call; AirChat's call ids are invite ids, so
/// this keeps the mapping. Events for calls it didn't show are ignored.
class CallKitSystemCallUi implements SystemCallUi {
  CallKitSystemCallUi() {
    _events = FlutterCallkitIncoming.onEvent.listen(
      _onEvent,
      onError: (Object e) => log('System call event failed: $e'),
    );
  }

  static bool get supported => Platform.isAndroid || Platform.isIOS;

  /// Android 14+: ringing over the lock screen needs the full-screen
  /// intent permission, which the user grants in system settings.
  static Future<void> requestPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      if (!await FlutterCallkitIncoming.canUseFullScreenIntent()) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (e) {
      log('Full-screen intent permission request failed: $e');
    }
  }

  /// How long the system rings before giving up. The caller hangs up
  /// after 60 s (`CallStateProvider`), so this only covers a lost end.
  static const ringFor = Duration(seconds: 65);

  late final StreamSubscription<CallEvent?> _events;
  final _actions = StreamController<SystemCallAction>.broadcast();
  final _uuidOf = <String, String>{};
  final _callOf = <String, String>{};

  @override
  Stream<SystemCallAction> get actions => _actions.stream;

  void _onEvent(CallEvent? event) {
    final (uuid, type) = switch (event) {
      CallEventActionCallAccept(:final callKitParams) => (
        callKitParams.id,
        SystemCallActionType.accept,
      ),
      CallEventActionCallDecline(:final callKitParams) => (
        callKitParams.id,
        SystemCallActionType.decline,
      ),
      CallEventActionCallEnded(:final callKitParams) => (
        callKitParams.id,
        SystemCallActionType.end,
      ),
      CallEventActionCallToggleMute(:final id, :final isMuted) => (
        id,
        isMuted ? SystemCallActionType.mute : SystemCallActionType.unmute,
      ),
      _ => (null, null),
    };
    final callId = uuid == null ? null : _callOf[uuid];
    if (callId == null || type == null) return;
    _actions.add(SystemCallAction(type, callId));
  }

  @override
  Future<void> showIncoming({
    required String callId,
    required String name,
    required bool video,
  }) async {
    final uuid = const Uuid().v4();
    _uuidOf[callId] = uuid;
    _callOf[uuid] = callId;
    await FlutterCallkitIncoming.showCallkitIncoming(
      CallKitParams(
        id: uuid,
        nameCaller: name,
        appName: 'AirChat',
        handle: video ? 'AirChat video call' : 'AirChat voice call',
        type: video ? 1 : 0,
        duration: ringFor.inMilliseconds,
        // The app logs missed calls itself.
        missedCallNotification: const NotificationParams(
          showNotification: false,
        ),
        extra: {'callId': callId},
        android: const AndroidParams(
          isCustomNotification: true,
          isShowLogo: false,
          isShowFullLockedScreen: true,
          backgroundColor: '#005CAE',
          actionColor: '#4CAF50',
          textColor: '#FFFFFF',
          incomingCallNotificationChannelName: 'Incoming calls',
          textAccept: 'Accept',
          textDecline: 'Decline',
        ),
        ios: IOSParams(
          handleType: 'generic',
          supportsVideo: video,
          maximumCallGroups: 1,
          maximumCallsPerCallGroup: 1,
          supportsDTMF: false,
          supportsHolding: false,
          supportsGrouping: false,
          supportsUngrouping: false,
          // There's no number to call back: keep LAN calls out of the
          // phone's Recents.
          includesCallsInRecents: false,
          configureAudioSession: true,
          audioSessionMode: video ? 'videoChat' : 'voiceChat',
        ),
      ),
    );
  }

  @override
  Future<void> connected(String callId) async {
    final uuid = _uuidOf[callId];
    if (uuid != null) await FlutterCallkitIncoming.setCallConnected(uuid);
  }

  @override
  Future<void> end(String callId) async {
    final uuid = _uuidOf.remove(callId);
    if (uuid == null) return;
    // Forget it first: the system reports the end back as an event, which
    // must not end the next call.
    _callOf.remove(uuid);
    await FlutterCallkitIncoming.endCall(uuid);
  }

  @override
  Future<void> setMuted(String callId, bool muted) async {
    final uuid = _uuidOf[callId];
    if (uuid != null) {
      await FlutterCallkitIncoming.muteCall(uuid, isMuted: muted);
    }
  }

  Future<void> dispose() async {
    await _events.cancel();
    await _actions.close();
  }
}
