/// Decides whether to accept a peer's identity during the handshake.
///
/// The transport calls [check] after verifying the handshake signature (v2)
/// or, for a protocol v1 peer, with `identityKey == null`. Implementations
/// remember keys (trust on first use) and refuse a peer whose key changed or
/// that falls back to v1 after having used v2 (downgrade).
abstract interface class PeerTrust {
  Future<bool> check(
    String peerId, {
    required List<int>? identityKey,
    String? displayName,
  });
}

/// In-memory trust on first use. The app uses a database-backed
/// implementation; this one is for tests and before storage is ready.
class MemoryPeerTrust implements PeerTrust {
  final Map<String, List<int>> _keys = {};

  @override
  Future<bool> check(
    String peerId, {
    required List<int>? identityKey,
    String? displayName,
  }) async {
    final known = _keys[peerId];
    if (identityKey == null) return known == null;
    if (known == null) {
      _keys[peerId] = List.unmodifiable(identityKey);
      return true;
    }
    return _equal(known, identityKey);
  }
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
