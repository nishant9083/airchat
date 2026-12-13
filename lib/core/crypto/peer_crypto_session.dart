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
/// The ephemeral keys are not authenticated here. Protocol v2 signs them with
/// each device's `DeviceIdentity` (see `LanConnectionService`); protocol v1
/// peers remain unauthenticated. See `docs/security/threat-model.md`.
class PeerCryptoSession {
  PeerCryptoSession._(this._keyPair);

  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();

  /// HKDF salt for protocol v1. Changing it breaks compatibility with 1.x.
  static const List<int> _hkdfNonceV1 = [1];

  /// Prefix of the v2 HKDF salt; the two ephemeral keys follow, sorted.
  static const String _v2Label = 'airchat-v2';

  final SimpleKeyPair _keyPair;
  SecretKey? _key;

  /// Creates a session with a fresh ephemeral key pair.
  static Future<PeerCryptoSession> create() async =>
      PeerCryptoSession._(await _x25519.newKeyPair());

  /// Whether [establish] has completed and messages can be encrypted.
  bool get isEstablished => _key != null;

  Future<List<int>> get publicKey async =>
      (await _keyPair.extractPublicKey()).bytes;

  Future<String> get publicKeyBase64 async => base64Encode(await publicKey);

  /// Derives the shared AES key from the peer's base64 X25519 public key.
  ///
  /// With [protocol] 2 the HKDF salt also covers both ephemeral keys, so the
  /// key is bound to this exact exchange. Protocol 1 keeps the 1.x salt.
  ///
  /// Throws [FormatException] for a malformed key.
  Future<void> establish(String peerPublicKeyBase64, {int protocol = 1}) async {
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
      nonce: protocol >= 2 ? await _v2Salt(bytes) : _hkdfNonceV1,
    );
  }

  Future<List<int>> _v2Salt(List<int> peerKey) async {
    final own = await publicKey;
    final first = _lessThan(own, peerKey) ? own : peerKey;
    final second = identical(first, own) ? peerKey : own;
    return [...utf8.encode(_v2Label), ...first, ...second];
  }

  static bool _lessThan(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return a[i] < b[i];
    }
    return false;
  }

  /// The derived AES key, for the file-chunk worker isolate
  /// (`ChunkCipherWorker`), which can't share this object. Keep it inside
  /// the transport.
  Future<List<int>> exportKeyBytes() => _requireKey.extractBytes();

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
