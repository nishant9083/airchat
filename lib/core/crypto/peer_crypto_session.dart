import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Encrypted result of [PeerCryptoSession.encrypt]. Field names match the v1
/// wire format; see `docs/transport/protocol.md`.
typedef EncryptedPayload = ({String nonce, List<int> cipherText, String mac});

/// End-to-end encryption state for **one** connection to **one** peer.
///
/// v1.0 kept a single key pair and shared key for the whole app, so a second
/// connection replaced the first peer's key and broke that chat. Every
/// connection now owns its own session.
///
/// Handshake (wire-compatible with v1.0):
/// 1. [PeerCryptoSession.create] makes an ephemeral X25519 key pair.
/// 2. Send [publicKeyBase64] to the peer.
/// 3. Call [establish] with the peer's public key. HKDF-SHA256 derives a
///    256-bit AES-GCM key from the shared secret.
///
/// Limitation: the keys are not authenticated, so an active attacker on the
/// LAN could intercept the exchange (man-in-the-middle). Identity keys and
/// verification arrive in M2. See `docs/security/threat-model.md`.
class PeerCryptoSession {
  PeerCryptoSession._(this._keyPair);

  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();

  /// HKDF parameters. Changing them breaks compatibility with older peers.
  static const List<int> _hkdfNonce = [1];

  final SimpleKeyPair _keyPair;
  SecretKey? _key;

  /// Creates a session with a fresh ephemeral key pair.
  static Future<PeerCryptoSession> create() async =>
      PeerCryptoSession._(await _x25519.newKeyPair());

  /// Whether [establish] has completed and messages can be encrypted.
  bool get isEstablished => _key != null;

  Future<String> get publicKeyBase64 async =>
      base64Encode((await _keyPair.extractPublicKey()).bytes);

  /// Derives the shared AES key from the peer's base64 X25519 public key.
  ///
  /// Throws [FormatException] for a malformed key.
  Future<void> establish(String peerPublicKeyBase64) async {
    final bytes = base64Decode(peerPublicKeyBase64);
    if (bytes.length != 32) {
      throw const FormatException('X25519 public key must be 32 bytes');
    }
    final shared = await _x25519.sharedSecretKey(
      keyPair: _keyPair,
      remotePublicKey: SimplePublicKey(bytes, type: KeyPairType.x25519),
    );
    _key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(await shared.extractBytes()),
      nonce: _hkdfNonce,
    );
  }

  SecretKey get _requireKey =>
      _key ?? (throw StateError('Crypto session not established'));

  /// Encrypts [plain] with AES-256-GCM and a fresh random nonce.
  ///
  /// Set [inIsolate] for large payloads so the UI thread stays responsive.
  Future<EncryptedPayload> encrypt(
    List<int> plain, {
    bool inIsolate = false,
  }) async {
    final key = _requireKey;
    final box = inIsolate
        ? await Isolate.run(() => _aes.encrypt(plain, secretKey: key))
        : await _aes.encrypt(plain, secretKey: key);
    return (
      nonce: base64Encode(box.nonce),
      cipherText: box.cipherText,
      mac: base64Encode(box.mac.bytes),
    );
  }

  /// Decrypts and authenticates a payload from [encrypt].
  ///
  /// Throws [SecretBoxAuthenticationError] if the data was tampered with or
  /// encrypted under a different key.
  Future<Uint8List> decrypt({
    required String nonce,
    required List<int> cipherText,
    required String mac,
    bool inIsolate = false,
  }) async {
    final key = _requireKey;
    final box = SecretBox(
      cipherText,
      nonce: base64Decode(nonce),
      mac: Mac(base64Decode(mac)),
    );
    final plain = inIsolate
        ? await Isolate.run(() => _aes.decrypt(box, secretKey: key))
        : await _aes.decrypt(box, secretKey: key);
    return plain is Uint8List ? plain : Uint8List.fromList(plain);
  }
}
