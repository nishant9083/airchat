# Encryption

Chat messages and files are end-to-end encrypted between two devices. No
server is involved, and the keys never leave the devices.

## Summary

| Property | Protocol v2 (1.2 ↔ 1.2) | Protocol v1 (with 1.0/1.1) |
|---|---|---|
| Key exchange | X25519, new key pair per connection | same |
| Key derivation | HKDF-SHA256, salt `"airchat-v2"` + both ephemeral keys | HKDF-SHA256, salt `[0x01]` |
| Cipher | AES-256-GCM, random 96-bit nonce per message | same |
| Integrity | GCM tag; tampered data is rejected | same |
| Replay and reflection | Each frame carries a sequence number bound, with its direction, into the GCM tag; repeats and frames sent back to their sender are refused ([protocol 4.3b](../transport/protocol.md#43b-sealed-envelope-v2)) | **None** |
| Scope | One key per **connection** (and therefore per peer) | same |
| Peer authentication | Ed25519 identity key signs the handshake; trust on first use; optional safety-number check | **None** |
| Covers | chat messages, receipts, call signalling, file contents, file names and sizes | chat messages, call signalling, file contents |
| Files | Each 64 KiB chunk sealed separately, bound to its file and position | Whole file sealed once |
| Calls (voice and video) | WebRTC DTLS-SRTP; fingerprints exchanged inside this encrypted, authenticated connection ([calls](../transport/calls.md#why-it-is-secure)) | raw PCM, **unencrypted**; no video |
| Does not cover | discovery packets | same, plus call audio and file headers (name, size) |

The wire format is in [protocol.md](../transport/protocol.md#21-handshake)
(v1) and [protocol.md section 4](../transport/protocol.md#4-protocol-v2) (v2).

## Identity keys

`lib/core/crypto/device_identity.dart`

Each install has one long-term **Ed25519** key pair, its identity. It is
created on first launch of 1.2 and never changes unless the app's data is
wiped.

- The 32-byte private seed is kept in the **platform keystore**
  (`IdentityStore`, `lib/core/crypto/identity_store.dart`): Keychain on
  iOS and macOS (this device only, not in backups), Android Keystore,
  DPAPI on Windows, the Secret Service (GNOME Keyring, KWallet) on Linux.
- Builds before 1.2 kept it in the settings file. On first start it is
  copied to the keystore, read back, and only then deleted from the file,
  so the device keeps its identity and contacts see no key change. The
  settings file is then compacted: Hive only appends a "deleted" record,
  so without it the old record, key included, would stay on disk.
  Checked on an Android phone upgrading from the previous build.
- If the keystore fails (for example a Linux desktop without a running
  keyring) the key stays in the settings file rather than being replaced:
  a new key would look like a different device to every contact.
- In a v2 handshake each side signs its ephemeral X25519 key together with
  its `userId` and the other side's `connectionId`. The peer checks the
  signature against the identity key in `CONN_INIT`, so a man-in-the-middle
  can't swap in their own ephemeral key without also presenting a different
  identity key.

After deriving the key, each side sends an encrypted `READY` frame, and a
connection counts as open only when the peer's `READY` decrypts. This
confirms both sides hold the same key and that **both** accepted each
other, so nothing is sent to a peer that is still refusing the connection.
See [protocol.md](../transport/protocol.md#43a-key-confirmation-ready).

```dart
final identity = await DeviceIdentity.generate();      // or fromSeed(seed)
final sig = await identity.sign(bytes);
await DeviceIdentity.verify(bytes, signature: sig, publicKey: key);
```

## Trust on first use

The transport asks a `PeerTrust` (`lib/transport/peer_trust.dart`) whether to
accept a peer. The app uses `DbPeerTrust` (`lib/data/db_peer_trust.dart`),
which keeps keys in the `peer_identities` table:

| Situation | Result |
|---|---|
| First v2 connection from a `userId` | Key remembered, connection accepted |
| Same key as remembered | Accepted |
| **Different key** | Refused. The new key is kept as *pending* and a notice appears in the chat. Messages are blocked until the user accepts the new key in **Security code** |
| v1 connection from a `userId` whose key is known | Refused (downgrade), with a notice |
| v1 connection from an unknown `userId` | Accepted, unauthenticated (an older AirChat) |

A key can change legitimately when the other person reinstalls the app.
Accepting the new key marks the contact as not verified.

## Safety numbers

Trust on first use only proves that it is the *same* device as last time.
To rule out an attacker on the very first connection, both users compare a
**security code** (chat menu → *Security code*):

- `safetyNumber(keyA, keyB)` hashes the two identity keys (sorted) with
  SHA-256 and shows the first 30 bytes as 60 digits in 12 groups.
- Both devices show the same code. If it matches (read aloud, or side by
  side), the user taps **Mark as verified**.
- The dialog can also accept a pending key or forget the stored key.

In person, scanning the other device's QR code does the same in one step:
the code carries its identity key, and the scan marks the contact verified
only if that key matches (or pins it for a new contact). See
[QR codes](../features/qr.md#what-scanning-does).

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
  The v1 file path does this for files over 2 MiB so the UI doesn't stutter.
- `exportKeyBytes()` hands the session key to the chunk worker below.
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

## File chunks (v2)

`lib/transport/lan/files/chunk_cipher.dart`

v2 files are split into 64 KiB chunks. Each one is a separate AES-256-GCM
message under the session key, with a fresh random nonce and associated
data that names the file id, the chunk index and whether it is the last
chunk. That means:

- a chunk can't be replayed at another position or into another file;
- a file can't be cut short by marking an earlier chunk as last;
- a modified chunk is rejected on its own, without waiting for the end of
  the file. The receiver then deletes what it has and cancels.

`ChunkCipherWorker` runs sealing and opening on one background isolate per
connection, so only one chunk per direction is in memory at a time and the
UI thread never encrypts. The receiver also checks order and length (see
[protocol 4.6](../transport/protocol.md#46-file-transfer-v2)).

Received data is written decrypted to the `.partial` folder while a
transfer is unfinished, like any received file. It is not encrypted at rest
(see the [threat model](threat-model.md)).

## Nonces

Each `encrypt` call makes a random 12-byte nonce. With random nonces,
AES-GCM stays safe for well over 2³² messages under one key, far more than
a chat session sends, and keys change on every new connection anyway. File
chunks count too: even the largest allowed file (64 GiB) is about a million
chunks.

## Planned

- Identity seed in the platform keystore (`flutter_secure_storage`).
- Message counters against replay within a connection.
