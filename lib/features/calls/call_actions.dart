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

  @override
  Future<void> accept(String peerId, {bool camera = true}) async {
    _call.acceptCall();
    await _connection.sendCallAccept(peerId, camera: camera);
  }

  @override
  Future<void> reject(String peerId) async {
    await _call.recordCallLog();
    _call.endCall();
    await _connection.sendCallReject(peerId);
    await _connection.endCallAudio();
  }

  @override
  Future<void> hangUp(String peerId) async {
    final id = _call.callId;
    await _call.recordCallLog();
    _call.endCall();
    if (id != null) await _connection.sendCallEnd(peerId, id);
    await _connection.endCallAudio();
  }

  @override
  Future<void> setMuted(bool muted) => _call.setMuted(muted);
}
