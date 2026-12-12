import 'dart:convert';

import 'package:airchat/core/crypto/peer_crypto_session.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the handshake between two sessions, as two peers would.
Future<(PeerCryptoSession, PeerCryptoSession)> pair() async {
  final a = await PeerCryptoSession.create();
  final b = await PeerCryptoSession.create();
  await a.establish(await b.publicKeyBase64);
  await b.establish(await a.publicKeyBase64);
  return (a, b);
}

void main() {
  test('both sides derive the same key and round-trip a message', () async {
    final (a, b) = await pair();
    final enc = await a.encrypt(utf8.encode('hello'));
    final plain = await b.decrypt(
      nonce: enc.nonce,
      cipherText: enc.cipherText,
      mac: enc.mac,
    );
    expect(utf8.decode(plain), 'hello');
  });

  test('uses a fresh nonce for every message', () async {
    final (a, _) = await pair();
    final e1 = await a.encrypt([1, 2, 3]);
    final e2 = await a.encrypt([1, 2, 3]);
    expect(e1.nonce, isNot(e2.nonce));
    expect(e1.cipherText, isNot(e2.cipherText));
  });

  test('rejects tampered ciphertext', () async {
    final (a, b) = await pair();
    final enc = await a.encrypt(utf8.encode('pay 10'));
    final tampered = List<int>.of(enc.cipherText)..[0] ^= 0x01;
    expect(
      () => b.decrypt(nonce: enc.nonce, cipherText: tampered, mac: enc.mac),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test(
    'sessions with different peers are isolated (v1.0 multi-peer bug)',
    () async {
      // Peer A connects first, then peer C. In v1.0 the second handshake
      // replaced the first key, so A's messages no longer decrypted.
      final (meWithA, a) = await pair();
      final (meWithC, c) = await pair();

      final fromA = await a.encrypt(utf8.encode('from A'));
      final fromC = await c.encrypt(utf8.encode('from C'));

      expect(
        utf8.decode(
          await meWithA.decrypt(
            nonce: fromA.nonce,
            cipherText: fromA.cipherText,
            mac: fromA.mac,
          ),
        ),
        'from A',
      );
      expect(
        utf8.decode(
          await meWithC.decrypt(
            nonce: fromC.nonce,
            cipherText: fromC.cipherText,
            mac: fromC.mac,
          ),
        ),
        'from C',
      );
      // A message cannot be decrypted with the other peer's session.
      expect(
        () => meWithC.decrypt(
          nonce: fromA.nonce,
          cipherText: fromA.cipherText,
          mac: fromA.mac,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    },
  );

  test('isolate path gives the same result as the main-thread path', () async {
    final (a, b) = await pair();
    final data = List<int>.generate(100000, (i) => i % 251);
    final enc = await a.encrypt(data, inIsolate: true);
    final plain = await b.decrypt(
      nonce: enc.nonce,
      cipherText: enc.cipherText,
      mac: enc.mac,
      inIsolate: true,
    );
    expect(plain, data);
  });

  test('refuses to encrypt before the handshake', () async {
    final s = await PeerCryptoSession.create();
    expect(s.isEstablished, isFalse);
    expect(() => s.encrypt([1]), throwsStateError);
  });

  test('rejects a malformed peer key', () async {
    final s = await PeerCryptoSession.create();
    expect(() => s.establish(base64Encode([1, 2, 3])), throwsFormatException);
  });
}
