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
  int _protocol = 1;

  /// v2 sealing: which way a frame travels (1 or 2, from the order of the
  /// two ephemeral keys, so the two sides differ without being told), the
  /// next sequence number to send, and the sequence numbers already
  /// accepted.
  int _ownDirection = 0;
  int _peerDirection = 0;
  int _sendSeq = 0;
  final _received = ReplayWindow();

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
    _protocol = protocol;
    final ownFirst = _lessThan(await publicKey, bytes);
    _ownDirection = ownFirst ? 1 : 2;
    _peerDirection = ownFirst ? 2 : 1;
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

  /// The associated data of a v2 sealed frame: label, direction, sequence
  /// number. Authenticated, not sent (the sequence number travels in the
  /// envelope).
  static List<int> _aad(int direction, int seq) {
    final b = ByteData(8)..setUint64(0, seq);
    return [
      ...utf8.encode('airchat-v2-seal'),
      direction,
      ...b.buffer.asUint8List(),
    ];
  }

  /// Encrypts one message into the envelope sent in sealed frames
  /// (`docs/transport/protocol.md`, section 2.3).
  ///
  /// - Protocol 1: `{nonce, cipherText, mac}` with the cipher text as a
  ///   JSON array of bytes, as 1.x expects.
  /// - Protocol 2: `{seq, nonce, ct, mac}`, cipher text in base64. The
  ///   sequence number and this side's direction are bound into the GCM
  ///   associated data, so a recorded frame can't be replayed, and a frame
  ///   can't be reflected back to the device that sent it.
  Future<Map<String, Object>> seal(
    List<int> plain, {
    bool inIsolate = false,
  }) async {
    if (_protocol < 2) {
      final enc = await encrypt(plain, inIsolate: inIsolate);
      return {'nonce': enc.nonce, 'cipherText': enc.cipherText, 'mac': enc.mac};
    }
    final key = _requireKey;
    final seq = _sendSeq++;
    final aad = _aad(_ownDirection, seq);
    final box = inIsolate
        ? await Isolate.run(() => _aes.encrypt(plain, secretKey: key, aad: aad))
        : await _aes.encrypt(plain, secretKey: key, aad: aad);
    return {
      'seq': seq,
      'nonce': base64Encode(box.nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  /// Opens an envelope from the peer's [seal].
  ///
  /// Throws [SecretBoxAuthenticationError] for tampered, reflected or wrongly
  /// keyed frames, and [ReplayedFrame] for a sequence number already seen
  /// (or too old to tell).
  Future<Uint8List> open(
    Map<String, dynamic> envelope, {
    bool inIsolate = false,
  }) async {
    if (_protocol < 2) {
      return decrypt(
        nonce: envelope['nonce'] as String,
        cipherText: List<int>.from(envelope['cipherText'] as List),
        mac: envelope['mac'] as String,
        inIsolate: inIsolate,
      );
    }
    final seq = envelope['seq'];
    if (seq is! int || seq < 0) {
      throw const FormatException('Sealed frame without a sequence number');
    }
    if (!_received.isNew(seq)) throw ReplayedFrame(seq);
    final key = _requireKey;
    final box = SecretBox(
      base64Decode(envelope['ct'] as String),
      nonce: base64Decode(envelope['nonce'] as String),
      mac: Mac(base64Decode(envelope['mac'] as String)),
    );
    final aad = _aad(_peerDirection, seq);
    final plain = inIsolate
        ? await Isolate.run(() => _aes.decrypt(box, secretKey: key, aad: aad))
        : await _aes.decrypt(box, secretKey: key, aad: aad);
    // Only authentic frames move the window.
    _received.accept(seq);
    return plain is Uint8List ? plain : Uint8List.fromList(plain);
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

/// A v2 sealed frame whose sequence number was already accepted.
class ReplayedFrame implements Exception {
  const ReplayedFrame(this.seq);

  final int seq;

  @override
  String toString() => 'ReplayedFrame($seq)';
}

/// Which sequence numbers have been accepted on one connection.
///
/// TCP keeps frames in order, but a device seals some frames on a
/// background isolate, so they can leave slightly out of order. Anything
/// within [size] of the highest number accepted is allowed once; older
/// numbers are refused because they can no longer be told apart from
/// replays.
class ReplayWindow {
  ReplayWindow({this.size = 1024});

  final int size;
  int _highest = -1;
  final _seen = <int>{};

  bool isNew(int seq) =>
      seq > _highest || (seq > _highest - size && !_seen.contains(seq));

  void accept(int seq) {
    _seen.add(seq);
    if (seq > _highest) {
      _highest = seq;
      _seen.removeWhere((s) => s <= _highest - size);
    }
  }
}
