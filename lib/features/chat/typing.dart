import 'dart:async';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tells the other device while this one is typing (`typing` messages,
/// protocol 4.7). Throttled: "typing" at most every [refresh] while keys
/// are pressed, "stopped" after [idle] without one, on send, or when the
/// text is cleared.
class TypingSender {
  TypingSender({
    required this.send,
    this.refresh = const Duration(seconds: 3),
    this.idle = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<void> Function(bool typing) send;
  final Duration refresh;
  final Duration idle;
  final DateTime Function() _now;

  bool _active = false;
  DateTime? _lastSent;
  Timer? _idleTimer;

  /// Call on every text change.
  void onTextChanged(String text) {
    if (text.trim().isEmpty) {
      stop();
      return;
    }
    final now = _now();
    final last = _lastSent;
    if (!_active || last == null || now.difference(last) >= refresh) {
      _active = true;
      _lastSent = now;
      _send(true);
    }
    _idleTimer?.cancel();
    _idleTimer = Timer(idle, stop);
  }

  /// Typing ended: sent, cleared, or the chat closed.
  void stop() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (!_active) return;
    _active = false;
    _lastSent = null;
    _send(false);
  }

  void _send(bool typing) => unawaited(
    send(typing).catchError((Object e) => log('Typing update failed: $e')),
  );
}

/// Whether [peerId] is typing, from the incoming messages. "Typing" expires
/// after [expiry] without a refresh (a lost "stopped", or the other device
/// went away), and ends as soon as a message from them arrives.
Stream<bool> typingOf(
  Stream<Map<String, dynamic>> events,
  String peerId, {
  Duration expiry = const Duration(seconds: 6),
}) {
  late StreamController<bool> out;
  StreamSubscription<Map<String, dynamic>>? sub;
  Timer? timer;
  var current = false;

  void set(bool value) {
    timer?.cancel();
    if (value) timer = Timer(expiry, () => set(false));
    if (value == current) return;
    current = value;
    out.add(value);
  }

  out = StreamController<bool>(
    onListen: () {
      out.add(false);
      sub = events.listen((e) {
        if (e['from'] != peerId) return;
        switch (e['type']) {
          case 'typing':
            final typing = e['typing'];
            if (typing is bool) set(typing);
          case 'message' || null:
            set(false);
        }
      });
    },
    onCancel: () async {
      timer?.cancel();
      await sub?.cancel();
      await out.close();
    },
  );
  return out.stream;
}

/// "Typing…" for the chat header.
final typingProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, peerId) =>
      typingOf(ref.watch(connectionServiceProvider).messageEvents, peerId),
);

/// Sends this device's typing state to [peerId] if it can take it: v2
/// devices that are connected right now. Never queued: stale "typing" is
/// worse than none.
Future<void> sendTyping(
  ConnectionService connection,
  String peerId,
  bool typing,
) async {
  if (!connection.isConnected(peerId)) return;
  if (!connection.callsEncryptedWith(peerId)) return; // 1.0/1.1
  await connection.sendAction(peerId, {'type': 'typing', 'typing': typing});
}
