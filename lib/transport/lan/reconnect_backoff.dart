import 'package:flutter/foundation.dart';

/// When to try an unreachable auto-connect peer again.
///
/// After each failed attempt the wait grows through [steps] (5 s, 15 s,
/// 30 s, then every 60 s). Once a peer has been unreachable for
/// [slowAfter], it is tried every [slowStep]. [reset] (a sighting, a
/// network change, the app resumed, the connection dropped) starts over.
/// See docs/transport/discovery.md.
class ReconnectBackoff {
  ReconnectBackoff({
    this.steps = const [
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(seconds: 60),
    ],
    this.slowAfter = const Duration(hours: 1),
    this.slowStep = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final List<Duration> steps;
  final Duration slowAfter;
  final Duration slowStep;
  final DateTime Function() _clock;

  final Map<String, _State> _states = {};

  /// Whether [peerId] may be tried now. True for a peer not tried since it
  /// last connected or was [reset].
  bool isDue(String peerId) {
    final s = _states[peerId];
    return s == null || !_clock().isBefore(s.nextAt);
  }

  /// Records an attempt that hasn't succeeded (yet): the peer is next due
  /// after the following step.
  void attempted(String peerId) {
    final now = _clock();
    final s = _states[peerId];
    final failures = (s?.failures ?? 0) + 1;
    final since = s?.since ?? now;
    final wait = now.difference(since) >= slowAfter
        ? slowStep
        : steps[(failures - 1).clamp(0, steps.length - 1)];
    _states[peerId] = _State(failures, since, now.add(wait));
  }

  /// The peer connected, or is no longer wanted: forget its failures.
  void succeeded(String peerId) => _states.remove(peerId);

  /// Makes [peerId] due now and starts its steps over: something changed
  /// that may make it reachable.
  void reset(String peerId) => _states.remove(peerId);

  /// [reset] for every peer.
  void resetAll() => _states.clear();

  @visibleForTesting
  DateTime? nextAttempt(String peerId) => _states[peerId]?.nextAt;
}

class _State {
  _State(this.failures, this.since, this.nextAt);
  final int failures;

  /// First failed attempt since the peer was last connected.
  final DateTime since;
  final DateTime nextAt;
}
