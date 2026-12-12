# Wire protocol v1

This page specifies everything AirChat sends over the network. Protocol v1
is what AirChat 1.0 and 1.1 speak; 1.1 changed the implementation but not
the bytes, so the two versions can talk to each other.

All JSON is UTF-8. All integers in frame headers are big-endian.

## 1. Discovery (UDP, port 40401)

Each datagram is one JSON object, sent to the subnet broadcast address.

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

Receivers reject payloads larger than **16 MiB** (`maxFramePayload`) and
close the connection. Unknown frame types are ignored.

### 2.1 Handshake

Both sides run the same steps (there is no client/server role):

1. On connect, send `CONN_INIT`:
   ```json
   {"type": "connection-init", "userId": "<uuid>", "connectionId": "<uuid>", "timestamp": 1734000000000}
   ```
   Only `userId` is used by the receiver.
2. On receiving the peer's `CONN_INIT`, generate a fresh X25519 key pair for
   **this connection** and send `KEY_HANDSHAKE` with the base64 public key
   (32 bytes before encoding).
3. On receiving the peer's `KEY_HANDSHAKE`, derive the session key (2.2). The
   connection is now ready.

A `KEY_HANDSHAKE` before `CONN_INIT` is a protocol violation; the
connection is closed.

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

## Versioning

v1 has no version field. v2 (planned in M2) will start `CONN_INIT` with a
version number and use a binary encoding; v2 devices will fall back to v1
when talking to older peers.
