# Encryption

Chat messages and files are end-to-end encrypted between two devices. No
server is involved, and the keys never leave the devices.

## Summary

| Property | v1.1 |
|---|---|
| Key exchange | X25519 (ephemeral, new key pair per connection) |
| Key derivation | HKDF-SHA256, salt `[0x01]`, 32-byte output |
| Cipher | AES-256-GCM, random 96-bit nonce per message |
| Integrity | GCM tag; tampered data is rejected |
| Scope | One key per **connection** (and therefore per peer) |
| Peer authentication | **None** (see [threat model](threat-model.md)) |
| Covers | chat messages, call signalling, file contents |
| Does not cover | discovery packets, file headers (name, size), call audio |

The wire format is in [protocol.md](../transport/protocol.md#21-handshake).

## `PeerCryptoSession`

`lib/core/crypto/peer_crypto_session.dart`

```dart
final session = await PeerCryptoSession.create();   // new X25519 key pair
send(await session.publicKeyBase64);
await session.establish(peerPublicKeyBase64);       // derive AES key
final enc = await session.encrypt(bytes);            // ({nonce, cipherText, mac})
final plain = await session.decrypt(nonce: ..., cipherText: ..., mac: ...);
```

- `encrypt`/`decrypt` take `inIsolate: true` to run on a background isolate.
  The transport does this for files over 2 MiB so the UI doesn't stutter.
- `encrypt` before `establish` throws `StateError`.
- `establish` rejects keys that aren't exactly 32 bytes.
- `decrypt` throws `SecretBoxAuthenticationError` if the data was modified or
  encrypted under another key.

### Why one session per connection

v1.0 used one `EncryptionService` singleton for the whole app. When a second
device connected, its handshake replaced the key pair and shared key, so
messages from the first device stopped decrypting. v1.1 keeps a
`PeerCryptoSession` on each `_PeerConnection`.
`test/core/crypto/peer_crypto_session_test.dart` and the transport
integration test cover this.

## Nonces

Each `encrypt` call makes a random 12-byte nonce. With random nonces,
AES-GCM stays safe for well over 2³² messages under one key, far more than
a chat session sends, and keys change on every new connection anyway.

## Planned (M2)

- **Identity keys:** a long-term Ed25519 key per install, kept in secure
  storage, signing the ephemeral handshake keys.
- **Verification:** trust on first use, a safety number or QR code to
  verify a contact, and a warning when a known contact's key changes.
- **Noise-style handshake** (XX pattern) with forward secrecy and protection
  against replay.
- **Chunked file encryption**, so large files stream without being held in
  memory and can resume.
- Encrypted file headers.
