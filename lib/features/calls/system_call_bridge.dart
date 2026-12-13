import 'dart:async';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/system_call_ui.dart';

/// Keeps the system call screen ([SystemCallUi]) and the app's call state
/// in step.
///
/// - An incoming call rings with the system screen when AirChat isn't in
///   the foreground (in the foreground the in-app banner rings instead, so
///   it doesn't ring twice) and the setting is on.
/// - Once shown, the system screen follows the call: connected when
///   answered (anywhere), its mute button with the app's, gone when the
///   call ends.
/// - Its buttons act through [CallControl], like the app's own buttons.
///
/// Actions for calls it didn't show, or that already ended, are ignored:
/// the system reports an end back after [SystemCallUi.end], and a late tap
/// must not end the next call.
class SystemCallBridge {
  SystemCallBridge({
    required this.calls,
    required this.ui,
    required this.control,
    required this.enabled,
    required this.inForeground,
    required this.nameOf,
    required this.openCall,
  });

  final CallStateProvider calls;
  final SystemCallUi ui;
  final CallControl control;

  /// The "Use the phone's call screen" setting.
  final bool Function() enabled;
  final bool Function() inForeground;
  final String Function(String peerId) nameOf;

  /// Brings up the in-app call screen after answering from the system one.
  final void Function(String peerId) openCall;

  /// The call id shown in the system UI, if any.
  String? _shown;
  CallState? _lastState;
  bool _lastMuted = false;
  StreamSubscription<SystemCallAction>? _actions;

  String? get shownCallId => _shown;

  void start() {
    calls.addListener(_onState);
    _actions = ui.actions.listen(_onAction);
  }

  Future<void> dispose() async {
    calls.removeListener(_onState);
    await _actions?.cancel();
  }

  void _onState() {
    final state = calls.callState;
    final id = calls.callId;
    final peer = calls.currentCallUserId;
    if (state == CallState.ringing &&
        _shown == null &&
        id != null &&
        peer != null &&
        _lastState != CallState.ringing &&
        enabled() &&
        !inForeground()) {
      _shown = id;
      _run(
        ui.showIncoming(callId: id, name: nameOf(peer), video: calls.isVideo),
      );
    }
    final shown = _shown;
    if (shown != null) {
      if (state == CallState.ended || state == CallState.idle) {
        _shown = null;
        _run(ui.end(shown));
      } else if (state == CallState.inCall) {
        if (_lastState != CallState.inCall) _run(ui.connected(shown));
        if (calls.isMuted != _lastMuted) {
          _run(ui.setMuted(shown, calls.isMuted));
        }
      }
    }
    _lastState = state;
    _lastMuted = calls.isMuted;
  }

  Future<void> _onAction(SystemCallAction action) async {
    final peer = calls.currentCallUserId;
    if (action.callId != _shown || action.callId != calls.callId) return;
    if (peer == null) return;
    final state = calls.callState;
    switch (action.type) {
      case SystemCallActionType.accept:
        if (state != CallState.ringing) return;
        await control.accept(peer);
        openCall(peer);
      case SystemCallActionType.decline:
        if (state == CallState.ringing) await control.reject(peer);
      case SystemCallActionType.end:
        if (state == CallState.ringing) {
          await control.reject(peer);
        } else if (state == CallState.inCall || state == CallState.calling) {
          await control.hangUp(peer);
        }
      case SystemCallActionType.mute || SystemCallActionType.unmute:
        final muted = action.type == SystemCallActionType.mute;
        if (state == CallState.inCall && calls.isMuted != muted) {
          await control.setMuted(muted);
        }
    }
  }

  static void _run(Future<void> f) => unawaited(
    f.catchError((Object e) => log('System call screen failed: $e')),
  );
}
