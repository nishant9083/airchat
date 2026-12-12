# Wire protocol

This page specifies everything AirChat sends over the network.

- **v1** is what AirChat 1.0 and 1.1 speak. 1.1 changed the implementation
  but not the bytes.
- **v2** (since 1.2) adds signed identity keys, delivery and read receipts,
  and keepalive. It is negotiated per connection, so a 1.2 device still talks
  to 1.0 and 1.1 devices over v1. See [section 4](#4-protocol-v2).

All JSON is UTF-8. All integers in frame headers are big-endian.

## 1. Discovery (UDP, port 40401)

Each datagram is one JSON object, sent to the broadcast address of every
network interface and to `255.255.255.255`. Devices are also found by mDNS
(`_airchat._tcp`, see [discovery](discovery.md#mdns)); that is standard
DNS-SD, so it isn't repeated here.

**Announce** (every 2 seconds while discovering):
```json
{"type": "discovery", "userId": "<uuid v4>", "name": "<display name>", "port": 40402}
```

**Leave** (once, when discovery stops):
```json
{"type": "off", "userId": "<uuid v4>", "name": "<display name>", "port": 40402}
```

| Field | Meaning |
|---|---|
| `userId` | Stable random id, created on first launch (settings key `userId`) |
| `name` | Display name, shown to others |
| `port` | TCP port to connect to for messaging |

The sender's IP address is taken from the datagram's source address.

## 2. TCP framing (port 40402)

The TCP stream is a sequence of frames:

```
 0        1                5                     5+length
 ┌────────┬────────────────┬──────────────────────┐
 │ type   │ length (u32)   │ payload              │
 └────────┴────────────────┴──────────────────────┘
   1 byte    4 bytes BE      length bytes
```

| Type | Name | Payload | Encrypted |
|---|---|---|---|
| `0x01` | `CONN_INIT` | JSON, see 2.1 | no |
| `0x06` | `KEY_HANDSHAKE` | base64 X25519 public key (ASCII) | no |
| `0x02` | `CHAT_MSG` | JSON envelope, see 2.3 | yes |
| `0x03` | `FILE_HEADER` | JSON, see 2.4 | metadata no, key material n/a |
| `0x04` | `FILE_DATA` | raw ciphertext bytes (≤ 64 KiB in practice) | yes |
| `0x05` | `FILE_END` | empty | n/a |
| `0x07` | `PING` | empty (v2 only) | n/a |
| `0x08` | `PONG` | empty (v2 only) | n/a |
| `0x09` | `READY` | JSON envelope like 2.3, plaintext `airchat-v2-ready` (v2 only) | yes |

Receivers reject payloads larger than **16 MiB** (`maxFramePayload`) and
close the connection. Unknown frame types are ignored.

### 2.1 Handshake

Both sides run the same steps (there is no client/server role):

1. On connect, send `CONN_INIT`:
   ```json
   {"type": "connection-init", "userId": "<uuid>", "connectionId": "<uuid>", "timestamp": 1734000000000}
   ```
   A v1 receiver uses only `userId`. v2 adds fields, see
   [4.1](#41-negotiation).
2. On receiving the peer's `CONN_INIT`, generate a fresh X25519 key pair for
   **this connection** and send `KEY_HANDSHAKE` with the base64 public key
   (32 bytes before encoding).
3. On receiving the peer's `KEY_HANDSHAKE`, derive the session key (2.2). The
   connection is now ready.

A `KEY_HANDSHAKE` before `CONN_INIT` is a protocol violation; the
connection is closed. Since 1.2 a second `CONN_INIT` or `KEY_HANDSHAKE` on
the same connection also closes it: otherwise a connected peer could rebind
the connection to another `userId`.

### 2.2 Key derivation

```
shared  = X25519(my_private, peer_public)
key     = HKDF-SHA256(ikm = shared, salt = [0x01], info = (empty), length = 32)
```

The `cryptography` package's `Hkdf.deriveKey(nonce: [1])` is used, and that
package uses `nonce` as the HKDF salt. Changing any parameter breaks
compatibility with older versions.

### 2.3 Encrypted messages (`CHAT_MSG`)

Payload is an envelope:
```json
{"nonce": "<base64 12 bytes>", "cipherText": [12, 200, ...], "mac": "<base64 16 bytes>"}
```

> `cipherText` is a JSON **array of byte values**, not base64. This is the v1
> format and inflates messages about 3.5×. v2 will fix it.

Decrypting with AES-256-GCM gives this JSON:
```json
{"type": "message", "from": "<sender userId>", "name": "<sender name>", "message": "Hello", "timestamp": "<message id>"}
```

| `type` | `message` | Meaning |
|---|---|---|
| `message` | text | A chat message |
| `call` | `__CALL_INVITE__`, `__CALL_ACCEPT__`, `__CALL_REJECT__`, `__CALL_END__` | Call signalling, see [calls](calls.md) |

`timestamp` is the sender's message id: a UUIDv7 since 1.2, an ISO-8601 time
string before. Receivers treat it as an opaque string.

`from` is informational only. Since 1.2 receivers ignore it and use the
`userId` of the connection the frame arrived on, so a peer cannot post under
another peer's id.

### 2.4 File transfer

```
FILE_HEADER  →  FILE_DATA × n  →  FILE_END
```

The whole file is encrypted **once** with AES-256-GCM. The ciphertext is
split across `FILE_DATA` frames, and the nonce and MAC travel in the header.

`FILE_HEADER` payload:
```json
{
  "type": "file",
  "from": "<sender userId>",
  "name": "<sender name>",
  "fileName": "photo.jpg",
  "fileSize": 123456,
  "nonce": "<base64>",
  "mac": "<base64>",
  "fileType": "image",
  "timestamp": "<message id>"
}
```

| Field | Notes |
|---|---|
| `fileName` | **Untrusted.** Receivers must sanitise it (AirChat ≥ 1.1 does) |
| `fileSize` | Size of the **ciphertext** in bytes, equal to the plaintext size for GCM |
| `fileType` | `image`, `video`, `audio` or `file`, chosen by extension |
| `timestamp` | The sender's message id (since 1.2; before, the time the transfer started). Identifies the transfer and becomes the receiver's message id, so both devices store the file under the same id. `from` is ignored as for messages |

Rules:
- Only one file may be in flight per connection. A new `FILE_HEADER` aborts
  any unfinished file.
- On `FILE_END` the receiver checks that the received byte count equals
  `fileSize`, then decrypts. A MAC failure means the file is rejected.

## 3. Calls (UDP, port 5555)

Raw, **unencrypted** 16-bit PCM audio datagrams. See [calls](calls.md).

## 4. Protocol v2

v2 keeps the framing, message formats and file transfer of v1 and changes
the handshake. Everything here applies only when **both** sides announce v2.

### 4.1 Negotiation

A 1.2 device adds three fields to `CONN_INIT`. Older versions ignore unknown
fields.

```json
{"type": "connection-init", "userId": "<uuid>", "connectionId": "<uuid v4>",
 "timestamp": 1734000000000,
 "protocol": 2, "identityKey": "<base64 Ed25519 public key>", "name": "<display name>",
 "port": 40402}
```

| Field | Meaning |
|---|---|
| `protocol` | Highest version the sender speaks |
| `identityKey` | The device's long-term Ed25519 public key (32 bytes), see [encryption](../security/encryption.md#identity-keys) |
| `connectionId` | Fresh random id for this connection. Already sent by v1, now used in the signature |
| `name` | Display name, so a notice can name the peer even before discovery |
| `port` | The TCP port the sender's server listens on, so the receiver can list it and reconnect later even if discovery never finds it |

If the peer's `CONN_INIT` has `protocol ≥ 2`, an `identityKey` and a
`connectionId`, and this device has an identity, the connection uses v2.
Otherwise it uses v1 exactly as in section 2.

### 4.2 Signed handshake

`KEY_HANDSHAKE` carries JSON instead of the bare key:

```json
{"key": "<base64 ephemeral X25519 public key>", "sig": "<base64 Ed25519 signature>"}
```

The signature covers this transcript:

```
"airchat-v2-handshake" ‖ 0x00 ‖ ephemeral key (32 bytes) ‖ signer userId ‖ 0x00 ‖ receiver's connectionId
```

(strings UTF-8). The receiver's `connectionId` is the one *it* sent in its
`CONN_INIT`, so a signature recorded on one connection can't be replayed on
another. The signer's `userId` binds the key to the id the connection is
known by.

The receiver then:

1. Verifies the signature with the `identityKey` from the peer's
   `CONN_INIT`. Invalid: close the connection.
2. Asks its trust store whether that key belongs to this `userId`
   ([trust on first use](../security/encryption.md#trust-on-first-use)).
   Refused: close the connection.
3. Derives the session key (4.3) and sends `READY` (4.3a).

### 4.3a Key confirmation (`READY`)

Each side sends `READY` once it has accepted the peer and derived the key.
The payload is the plaintext `airchat-v2-ready` encrypted under the session
key, in the same envelope as a `CHAT_MSG`. A connection becomes ready only
when the peer's `READY` arrives and decrypts to that text, so:

- neither side treats the connection as open until **both** have accepted
  each other. Without this, the side that decided first would send
  messages that the other side, still refusing the key, drops;
- it proves both sides derived the same key.

Rules: `READY` before `KEY_HANDSHAKE`, a second `READY`, or one that
doesn't decrypt closes the connection. So does a `CHAT_MSG` or
`FILE_HEADER` before the connection is ready.

### 4.3 Key derivation (v2)

```
shared = X25519(my_private, peer_public)
salt   = "airchat-v2" ‖ lower ephemeral key ‖ higher ephemeral key
key    = HKDF-SHA256(ikm = shared, salt = salt, info = (empty), length = 32)
```

The two ephemeral public keys are ordered bytewise so both sides compute the
same salt. A v1 and a v2 derivation never give the same key.

### 4.4 Receipts

Receipts travel as a normal encrypted `CHAT_MSG` whose plaintext is:

```json
{"type": "receipt", "from": "<sender userId>", "status": "delivered", "ids": ["<message id>", "..."]}
```

| `status` | Sent when |
|---|---|
| `delivered` | A text message was stored, or an incoming file finished |
| `read` | The message was seen: it arrived with the chat open, or the chat was opened later |

Rules:
- Receipts are only sent to v2 peers; a v1 peer would show them as text.
- A receiver acknowledges **duplicates** too. A sender resends unacknowledged
  text messages after a reconnect, and the receiver drops the copy (message
  ids are unique) but confirms it, so the sender stops resending.
- Status only moves forward (`sent → delivered → read`), so late or repeated
  receipts change nothing.
- As with messages, `from` is ignored and the connection's `userId` is used.

### 4.5 Keepalive

After the handshake, each side sends `PING` every 15 seconds. A `PING` is
answered with `PONG`. Any frame counts as a sign of life; if nothing at all
arrives for 45 seconds the connection is closed, so a peer that left
without closing the socket (Wi-Fi off, sleep) disappears quickly.

## Versioning

v1 has no version field: a missing `protocol` means v1. Each version adds
fields that older versions ignore, and a device uses the highest version
both sides announce.

A device that has seen a peer's identity key refuses later v1 connections
from that `userId`, because otherwise an attacker could skip authentication
by pretending to be an older version. See
[threat model](../security/threat-model.md).

Planned: a binary message encoding (the JSON byte arrays in 2.3 are large)
and streamed, resumable file chunks.
