import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// This install's long-term Ed25519 identity key.
///
/// It signs every v2 handshake so peers can tell they are talking to the same
/// device as last time (trust on first use) and can compare a
/// [safetyNumber] to rule out a man-in-the-middle.
/// See `docs/security/encryption.md`.
class DeviceIdentity {
  DeviceIdentity._(this._keyPair, this.publicKey);

  static final Ed25519 _ed25519 = Ed25519();

  final SimpleKeyPair _keyPair;

  /// The 32-byte public key sent to peers.
  final List<int> publicKey;

  /// Creates a new random identity.
  static Future<DeviceIdentity> generate() async =>
      _from(await _ed25519.newKeyPair());

  /// Restores an identity from the 32-byte [seed] returned by [seed].
  static Future<DeviceIdentity> fromSeed(List<int> seed) async {
    if (seed.length != 32) {
      throw const FormatException('Ed25519 seed must be 32 bytes');
    }
    return _from(await _ed25519.newKeyPairFromSeed(seed));
  }

  static Future<DeviceIdentity> _from(SimpleKeyPair pair) async =>
      DeviceIdentity._(pair, (await pair.extractPublicKey()).bytes);

  /// The private seed, for storage. Keep it secret.
  Future<List<int>> get seed => _keyPair.extractPrivateKeyBytes();

  String get publicKeyBase64 => base64Encode(publicKey);

  Future<List<int>> sign(List<int> data) async =>
      (await _ed25519.sign(data, keyPair: _keyPair)).bytes;

  /// Whether [signature] over [data] was made by [publicKey].
  static Future<bool> verify(
    List<int> data, {
    required List<int> signature,
    required List<int> publicKey,
  }) async {
    if (signature.length != 64 || publicKey.length != 32) return false;
    return _ed25519.verify(
      data,
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
      ),
    );
  }
}

/// A 60-digit code both users can compare (in person or by phone) to confirm
/// no one intercepted their connection. Same result on both devices.
///
/// SHA-256 over the two public keys in sorted order, shown as 12 groups of
/// 5 digits.
Future<String> safetyNumber(List<int> keyA, List<int> keyB) async {
  final ordered = [keyA, keyB]..sort(_compareBytes);
  final hash = await Sha256().hash([...ordered[0], ...ordered[1]]);
  final digits = StringBuffer();
  // 12 groups from 30 bytes: each 2.5 bytes → read 5 bytes per 2 groups.
  for (var i = 0; i < 30; i += 5) {
    var n = 0;
    for (var j = 0; j < 5; j++) {
      n = (n << 8) | hash.bytes[i + j];
    }
    // 40 bits → two 5-digit groups.
    digits
      ..write(((n >> 20) % 100000).toString().padLeft(5, '0'))
      ..write(' ')
      ..write(((n & 0xFFFFF) % 100000).toString().padLeft(5, '0'))
      ..write(' ');
  }
  return digits.toString().trim();
}

int _compareBytes(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}
