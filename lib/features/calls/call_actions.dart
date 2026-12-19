import 'package:airchat/core/logging/log.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Answering, declining and hanging up a call. One implementation for the
/// call screen, the floating window, the in-call banner and the system
/// call screen, so they can't drift apart.
abstract interface class CallControl {
  /// Answers; for a video call, [camera] false answers with voice only.
  Future<void> accept(String peerId, {bool camera = true});

  /// Declines a ringing call.
  Future<void> reject(String peerId);

  /// Ends the current call (also cancels one still ringing out).
  Future<void> hangUp(String peerId);

  Future<void> setMuted(bool muted);
}

final callActionsProvider = Provider<CallControl>(
  (ref) => CallActions(
    ref.read(callStateProvider),
    ref.watch(connectionServiceProvider),
  ),
);

class CallActions implements CallControl {
  CallActions(this._call, this._connection);

  final CallStateProvider _call;
  final ConnectionService _connection;

  /// If the caller can't be reached any more, the call ends here instead
  /// of sitting in "Connecting…".
  @override
  Future<void> accept(String peerId, {bool camera = true}) async {
    _call.acceptCall();
    try {
      await _connection.sendCallAccept(peerId, camera: camera);
    } catch (e) {
      log('Answering $peerId failed: $e');
      _call.endCall(reason: 'The caller is no longer reachable');
      await _connection.endCallAudio();
    }
  }

  // Hanging up and declining always release the microphone and camera,
  // even when the other side can't be told now (it is told when it
  // reconnects; see ConnectionService.sendCallEnd).

  @override
  Future<void> reject(String peerId) async {
    final id = _call.callId;
    try {
      await _call.recordCallLog();
      _call.endCall();
      await _connection.sendCallReject(peerId, callId: id);
    } finally {
      await _connection.endCallAudio();
    }
  }

  @override
  Future<void> hangUp(String peerId) async {
    final id = _call.callId;
    try {
      await _call.recordCallLog();
      _call.endCall();
      if (id != null) await _connection.sendCallEnd(peerId, id);
    } finally {
      await _connection.endCallAudio();
    }
  }

  @override
  Future<void> setMuted(bool muted) => _call.setMuted(muted);
}
