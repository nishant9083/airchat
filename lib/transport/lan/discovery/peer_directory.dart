import 'dart:async';

import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:flutter/foundation.dart';

/// How a peer was found.
enum SightingSource {
  /// UDP broadcast announce.
  broadcast,

  /// mDNS / DNS-SD (Bonjour).
  mdns,

  /// A unicast probe or its answer (scan, or looking for a contact on
  /// another subnet). Expires after [PeerDirectory.probeStaleAfter], since
  /// devices found this way don't keep announcing themselves.
  probe,

  /// The user typed the address, or a connection was made to or from it.
  /// Not expired by time: it stays until discovery stops or it is replaced.
  direct,
}

/// One observation of a peer at an address.
@immutable
class PeerSighting {
  const PeerSighting({
    required this.userId,
    required this.name,
    required this.host,
    required this.port,
    required this.source,
  });

  final String userId;
  final String name;
  final String host;
  final int port;
  final SightingSource source;

  @override
  String toString() => 'PeerSighting($userId "$name" $host:$port $source)';
}

/// Merges sightings from every discovery source into one list with one
/// entry per device, and forgets devices that stop announcing.
///
/// - A device seen through several sources or interfaces is listed once,
///   at the address it was most recently seen at.
/// - Broadcast and mDNS sightings expire after [staleAfter]; a device that
///   left without saying goodbye (Wi-Fi off, crash) disappears.
/// - Direct sightings don't expire, but a later broadcast or mDNS sighting
///   updates the address.
class PeerDirectory {
  PeerDirectory({
    this.staleAfter = const Duration(seconds: 10),
    this.probeStaleAfter = const Duration(minutes: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration staleAfter;

  /// How long a device found by a probe stays listed.
  final Duration probeStaleAfter;
  final DateTime Function() _clock;

  final Map<String, _Entry> _entries = {};
  Timer? _sweeper;

  /// The current peers, ordered by name. The service exposes this as
  /// `discoveredPeers`.
  final ValueNotifier<List<LanPeer>> peers = ValueNotifier(const []);

  /// Last address each peer was seen at, kept after it expires so a wanted
  /// peer can still be reconnected to when discovery is blocked.
  final Map<String, LanPeer> _lastKnown = {};

  LanPeer? lastKnown(String userId) => _lastKnown[userId];

  LanPeer? find(String userId) => _entries[userId]?.peer;

  /// Records a sighting. Returns true if the peer is new or its name or
  /// address changed.
  bool add(PeerSighting s) {
    final peer = LanPeer(
      userId: s.userId,
      name: s.name,
      ip: s.host,
      port: s.port,
    );
    _lastKnown[s.userId] = peer;
    final old = _entries[s.userId];
    final changed =
        old == null || old.peer != peer || old.peer.name != peer.name;
    _entries[s.userId] = _Entry(
      peer,
      expires: switch (s.source) {
        // Keep a direct entry's "no expiry", unless a timed source wins.
        SightingSource.direct => null,
        SightingSource.probe => _clock().add(probeStaleAfter),
        _ => _clock().add(staleAfter),
      },
    );
    if (changed) _publish();
    _ensureSweeper();
    return changed;
  }

  /// Starts the expiry clock of a direct entry (its connection closed).
  void expireDirect(String userId) {
    final e = _entries[userId];
    if (e == null || e.expires != null) return;
    _entries[userId] = _Entry(e.peer, expires: _clock().add(staleAfter));
    _ensureSweeper();
  }

  /// Removes a peer that said goodbye.
  void remove(String userId) {
    if (_entries.remove(userId) != null) _publish();
  }

  /// Drops expired entries. Called periodically; public for tests.
  @visibleForTesting
  void sweep() {
    final now = _clock();
    final before = _entries.length;
    _entries.removeWhere(
      (_, e) => e.expires != null && e.expires!.isBefore(now),
    );
    if (_entries.length != before) _publish();
  }

  void clear() {
    _sweeper?.cancel();
    _sweeper = null;
    if (_entries.isEmpty) return;
    _entries.clear();
    _publish();
  }

  void _ensureSweeper() {
    _sweeper ??= Timer.periodic(const Duration(seconds: 2), (_) => sweep());
  }

  void _publish() {
    final list = [for (final e in _entries.values) e.peer]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    peers.value = List.unmodifiable(list);
  }
}

class _Entry {
  _Entry(this.peer, {required this.expires});
  final LanPeer peer;

  /// Null for direct sightings, which don't expire.
  final DateTime? expires;
}
