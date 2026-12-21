# Wire protocol

This page specifies everything AirChat sends over the network.

- **v1** is what AirChat 1.0 and 1.1 speak. 1.1 changed the implementation
  but not the bytes.
- **v2** (since 1.2) adds signed identity keys, delivery and read receipts,
  keepalive, and streamed, resumable file transfer with encrypted file
  names. It is negotiated per connection, so a 1.2 device still talks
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

### 1.1 Probes (since 2.0)

Routers don't forward broadcasts, but they do forward unicast. A probe is
the same object with `"type": "probe"`, sent to one address on port
40401. A device that hears it (discovery on) lists the prober, and
answers the probe's source address and port alone with
`"type": "here"`:

```json
{"type": "probe", "userId": "<uuid v4>", "name": "<display name>", "port": 40402}
{"type": "here",  "userId": "<uuid v4>", "name": "<display name>", "port": 40402}
```

Answers are as small as the probe and capped at 20 a second, so a device
can't be used to flood another. Older versions ignore both types. Probes
are sent by **Scan network range** and when looking for a contact in the
/24 block it was last seen in (see
[discovery](discovery.md#scanning)).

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
| `0x0A` | `FILE_OFFER` | JSON envelope like 2.3, see 4.6 (v2 only) | yes |
| `0x0B` | `FILE_ACCEPT` | JSON envelope like 2.3, see 4.6 (v2 only) | yes |
| `0x0C` | `FILE_CHUNK` | binary, see 4.6 (v2 only) | yes |
| `0x0D` | `FILE_CANCEL` | JSON envelope like 2.3, see 4.6 (v2 only) | yes |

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
> format and inflates messages about 3.5×. Protocol v2 connections use a
> different envelope: see [4.3b](#43b-sealed-envelope-v2).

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

v1 only; v2 connections use [4.6](#46-file-transfer-v2).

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

Raw, **unencrypted** 16-bit PCM audio datagrams, used only when one side is
a 1.0/1.1 device. v2 devices use WebRTC ([4.8](#48-call-signalling-webrtc)).
See [calls](calls.md).

## 4. Protocol v2

v2 keeps the framing and message formats of v1, changes the handshake and
replaces file transfer. Everything here applies only when **both** sides announce v2.

### 4.1 Negotiation

A 1.2 device adds three fields to `CONN_INIT`. Older versions ignore unknown
fields.

```json
{"type": "connection-init", "userId": "<uuid>", "connectionId": "<uuid v4>",
 "timestamp": 1734000000000,
 "protocol": 2, "identityKey": "<base64 Ed25519 public key>", "name": "<display name>",
 "port": 40402, "addrs": ["192.168.0.115"], "features": ["peers"]}
```

| Field | Meaning |
|---|---|
| `protocol` | Highest version the sender speaks |
| `identityKey` | The device's long-term Ed25519 public key (32 bytes), see [encryption](../security/encryption.md#identity-keys) |
| `connectionId` | Fresh random id for this connection. Already sent by v1, now used in the signature |
| `name` | Display name, so a notice can name the peer even before discovery |
| `port` | The TCP port the sender's server listens on, so the receiver can list it and reconnect later even if discovery never finds it |
| `addrs` | Since 2.0: the sender's own IPv4 addresses (at most 8). A connection that arrives from an address not in this list came through NAT ([4.9](#49-nat-and-peer-exchange)) |
| `features` | Since 2.0: optional extras the sender understands. `peers`: peer exchange ([4.9](#49-nat-and-peer-exchange)) |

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

### 4.3b Sealed envelope (v2)

On v2 connections every encrypted frame (`READY`, `CHAT_MSG` and the v2
file control frames) uses this envelope instead of the one in 2.3:

```json
{"seq": 0, "nonce": "<base64 12 bytes>", "ct": "<base64>", "mac": "<base64 16 bytes>"}
```

- `ct` is the cipher text in base64 (about 2.7× smaller than the v1 byte
  array).
- `seq` counts the frames each side sends on this connection, from 0.
- The AES-GCM associated data is `"airchat-v2-seal"` ‖ direction (one byte)
  ‖ `seq` (8 bytes, big-endian). The direction is 1 for the side whose
  ephemeral key sorts first (4.3) and 2 for the other, so both sides know
  it without sending it.

A receiver refuses a frame whose `seq` it has already accepted, or that is
1024 or more below the highest it accepted, and closes the connection.
Together with the direction this stops someone on the network from
**replaying** a recorded frame or **reflecting** a frame back to the
device that sent it; v1 envelopes allow both. Frames may arrive a little
out of order (a device seals large ones on a background thread), which the
window allows. A frame without `seq`, or that fails authentication, closes
the connection.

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

### 4.6 File transfer v2

v2 connections never send `FILE_HEADER` / `FILE_DATA` / `FILE_END`. Files
travel in independently encrypted **64 KiB chunks**, so neither side holds a
whole file in memory, a dropped transfer continues where it stopped, and
the file name and size are encrypted.

```
sender                                      receiver
  FILE_OFFER   {id, fileName, fileSize, …} ──▶  find or create partial file
               ◀── FILE_ACCEPT {id, offset}
  FILE_CHUNK   index = offset / 65536      ──▶  decrypt, check, append
  …
  FILE_CHUNK   last                        ──▶  move into its media folder
               ◀── FILE_ACCEPT {id, offset: fileSize, done: true}
```

Like v1, one file is in flight per connection; transfers are queued.

**`FILE_OFFER`** (envelope plaintext):
```json
{
  "id": "<message id>",
  "fileName": "video.mp4",
  "fileSize": 1572857,
  "fileType": "video",
  "chunkSize": 65536,
  "fingerprint": "1572857:1765584000000",
  "caption": "At the beach"
}
```

| Field | Notes |
|---|---|
| `id` | The sender's message id (1–128 characters). Identifies the transfer across reconnects and becomes the receiver's message id |
| `fileName` | **Untrusted**, sanitised as in v1 |
| `fileSize` | Plaintext size in bytes, at most 64 GiB |
| `fileType` | `image`, `video`, `audio`, `file` or `sticker` (by extension, or `sticker` when the sender marks it so). The receiver accepts only these; anything else is stored as `file` |
| `chunkSize` | Must be `65536`; any other value is a protocol error |
| `fingerprint` | Opaque to the receiver. AirChat sends `size:modifiedMillis`. A different value on a resume means the source changed, so the receiver starts over |
| `caption` | Optional text shown with a photo or video; left out when there is none. **Untrusted**: the receiver keeps it only if it is a string, trims it, drops it when empty and cuts it to 1,024 characters. Not part of the v1 file header, so 1.x devices never see it |

A malformed offer closes the connection. A new offer replaces (pauses) any
unfinished incoming file on that connection.

**`FILE_ACCEPT`** (envelope plaintext): `{"id", "offset"}` asks for data from
byte `offset`, always a multiple of `chunkSize` (`0` for a new transfer).
`{"id", "offset": fileSize, "done": true}` means the receiver has the whole
file saved. It is sent after the last chunk, and instead of a resume offset
when an earlier attempt finished but the sender never saw the confirmation.
The sender reports success **only** on `done`. Bytes the OS accepted are not
bytes the receiver saved.

**`FILE_CHUNK`** payload (not JSON):
```
idLength (u8) ‖ id (UTF-8) ‖ index (u32 BE) ‖ flags (u8) ‖ sealed
```
- Flag bit 0 marks the last chunk. An empty file is one empty last chunk.
- `sealed` = `nonce (12) ‖ ciphertext ‖ mac (16)`, AES-256-GCM under the
  session key with a fresh random nonce. The associated data is
  `"airchat-v2-chunk" ‖ 0x00 ‖ id ‖ 0x00 ‖ index (u64 BE) ‖ last (u8)`.
  A chunk can't be moved to another file or position or falsely marked last
  without failing authentication.
- Every chunk but the last holds exactly `chunkSize` plaintext bytes; the last
  holds the rest.

The receiver rejects a chunk that is out of order, fails to decrypt, has
the wrong length, or ends the file early. It deletes what it received,
reports the transfer failed and sends `FILE_CANCEL`.

**`FILE_CANCEL`** (envelope plaintext): `{"id"}`. Either side may send it at
any time, also when the user cancels. The receiver deletes its partial data;
the sender stops sending chunks (its API throws `TransferCanceled`). The
transfer is not resumed: sending it again starts from offset 0.

**Resume.** The receiver keeps decrypted data in
`<received files>/.partial/<key>.part` with a JSON sidecar, where `key` is
the first 16 bytes of SHA-256(`senderId ‖ 0x00 ‖ id`) in hex, so peer
supplied ids never appear in paths. When a connection closes mid-transfer,
the sender reports the transfer *paused* and keeps it in its outbox. On
the next connection it offers the same `id` again. The receiver answers with
the length of the whole chunks it has, dropping any partial chunk. Chunks
that reached the receiver before the drop are still saved, so it may hold
more than the sender last saw confirmed; the resume continues from what it
has.

A reconnect replaces the old connection while that one may still be saving
such a chunk. Before answering the new offer, the receiver stops the file
on the old connection and waits for the chunk in hand, so the length it
answers matches the file and only one connection ever writes to it. The old
connection then closes without reporting the file *paused*, and a cancel
for the file goes over the new connection. After a
file is saved the sidecar stays as a small "done" marker. Partial files and
markers untouched for 7 days are deleted at startup.

### 4.7 Replies and message actions

A text message may answer another message. The `CHAT_MSG` plaintext (2.3)
then carries the id of the message it replies to:

```json
{"type": "message", "from": "…", "name": "…", "message": "Yes!", "timestamp": "<id>", "replyTo": "<message id>"}
```

v1 receivers ignore the extra field and show the text without the quote, so
replies are sent to every peer.

Reactions, edits and deletions are **actions**: encrypted `CHAT_MSG`
plaintexts with their own `type`. They are sent only to v2 peers (a v1 peer
would show them as text); for a v1 peer the change stays on the device that
made it.

| `type` | Fields | Receiver applies it when |
|---|---|---|
| `reaction` | `id`: target message; `emoji`: one emoji, or `""` to remove | the target exists in the conversation (either direction) and `emoji` is exactly one emoji (one grapheme cluster: skin tones, flags, keycaps and ZWJ sequences included) of at most 32 UTF-16 units |
| `edit` | `id`: target message; `message`: the new text | the target is a **text message the sender wrote** (incoming at the receiver) and not deleted |
| `delete` | `ids`: up to 500 target messages | for each target the sender wrote; the row stays as a "deleted" placeholder and its file is deleted |

```json
{"type": "reaction", "from": "…", "id": "<message id>", "emoji": "👍"}
{"type": "edit", "from": "…", "id": "<message id>", "message": "hello"}
{"type": "delete", "from": "…", "ids": ["<message id>", "…"]}
```

Rules:
- As everywhere, `from` is ignored and the connection's `userId` is used,
  so a peer can only edit or delete its own messages.
- Ids longer than 128 characters or of the wrong type are ignored, as are
  actions for unknown messages.
- Each side keeps at most one reaction per message: a new one replaces it.
- Actions for a peer that is not connected wait in the sender's
  `pending_actions` table and are sent in order **after** its queued
  messages, so an edit or deletion never arrives before its message.
- Editing or deleting a message that is still in the sender's outbox
  changes or removes it locally; nothing extra is sent.
- Actions are not acknowledged with receipts.

**Typing.** `{"type": "typing", "typing": true}` while the user types
(sent at most every 3 s), `false` when they stop, send or clear the text,
or after 5 s without a key press. v2 peers only, only while connected:
never stored, queued or acknowledged. Receivers show "typing…" until
`false`, a message from that peer, or 6 s without a refresh.

### 4.8 Call signalling (WebRTC)

After `__CALL_ACCEPT__`, v2 devices negotiate WebRTC with encrypted
messages of type `call_signal` (same envelope as 4.7, v2 only):

| Field | Meaning |
|---|---|
| `call` | The call id: the id of the `__CALL_INVITE__` message |
| `kind` | `offer`, `answer`, `ice`, `camera` or `restart` |
| `sdp` | For `offer` and `answer`: the session description |
| `restart` | On `offer` and `answer`: `true` for an ICE restart of a call already set up |
| `candidate`, `sdpMid`, `sdpMLineIndex` | For `ice`: one ICE candidate (at most 1 KiB) |
| `on` | For `camera`: whether the sender's camera is now on (bool) |

**Video calls.** A `__CALL_INVITE__` between v2 devices may carry
`"video": true`. Receivers only honour it from v2 peers; a v1 device never
gets the flag (it is called with voice). The SDP then includes video, and
either side may send no video of its own (answered "voice only", or no
working camera). A side that has no camera sends `camera` `on: false` once
at the start; turning the camera off or on later sends `camera` again.
Receivers ignore `camera` in voice calls and when `on` isn't a bool.

The caller sends the offer once it receives the accept; the callee answers.
Candidates may arrive before the description they belong to and are
queued. A receiver keeps at most 64 early signals per call (plus one offer
or answer) and ignores signals from anyone but the peer of the current
call. Receivers that don't know `call_signal` (any unknown `type`) must
ignore it, never show it as text.

**Reconnecting.** When an established call loses its media path, the
caller sends a new `offer` with `restart: true` (fresh ICE credentials);
the callee answers with `restart: true`, and candidates follow as usual.
Only the caller sends restart offers; a callee that lost the call sends
`kind: restart` (no other fields) to ask for one. Receivers ignore a
restart offer from the callee, and an offer without `restart` once the
call is set up. Senders retry every few seconds and when the connection
comes back.

**Ending.** Since 2.0, `__CALL_END__` and `__CALL_REJECT__` also carry
`"call": "<call id>"` (`__CALL_END__`'s message id is the call id as
before). A v2 receiver ignores an end or reject that doesn't name its
current call with that peer. A device that couldn't send an end (the peer
was unreachable) sends it when the peer reconnects, up to 10 minutes later.

Media then flows as DTLS-SRTP on UDP ports chosen by WebRTC, host
candidates only (no STUN/TURN). Because the DTLS fingerprints travel inside
the authenticated connection (4.2), the media keys are bound to the
devices' identity keys.

### 4.9 NAT and peer exchange

**NAT.** A peer whose incoming connection comes from an address that isn't
among its `addrs` came through NAT: its router rewrote the address. The
receiver doesn't save that address (it is the router's and can't be
dialled back) and shows that only the peer can connect. A peer that sends
no `addrs` (older versions) is never treated as NAT.

**Peer exchange** lets a device that moved be found again through a third
device that can still see it. It is used only between v2 peers that both
announce the `peers` feature, with encrypted messages (same envelope as
4.7):

```json
{"type": "peers_want", "ids": ["<userId>", ...]}
{"type": "peers", "peers": [{"userId": "<uuid>", "port": 40402,
                             "addrs": ["10.20.1.7", "192.168.1.30"]}]}
```

- `peers_want` lists the devices the sender is trying to reach (wanted or
  auto-connect, not connected), at most 100. It is sent after the
  handshake, when the sender's network changes, when a connection drops
  and when a device is added to auto-connect. Each one replaces the last.
- The receiver answers with `peers` for the asked devices that are
  connected to it now, and sends a new `peers` entry when one of them
  connects later. An entry gives where the receiver reached that device
  (left out if it came through NAT) plus the addresses that device
  announced, and its server port.
- Only devices the asker named by id are described, so nobody learns
  about devices it didn't already know.
- The receiver of `peers` ignores entries for devices it isn't looking
  for, entries about itself or the sender, and malformed ones (port not
  1–65535, addresses that aren't IPv4; at most 100 entries, 8 addresses
  each). It tries the others at once, after addresses from discovery and
  before remembered ones, for 10 minutes. These are only hints: the signed
  handshake still decides who answers.

Receivers that don't know `peers_want` or `peers` never get them, because
senders check `features` first.

## Versioning

v1 has no version field: a missing `protocol` means v1. Each version adds
fields that older versions ignore, and a device uses the highest version
both sides announce.

A device that has seen a peer's identity key refuses later v1 connections
from that `userId`, because otherwise an attacker could skip authentication
by pretending to be an older version. See
[threat model](../security/threat-model.md).

v2 replaced the JSON byte arrays of 2.3 with base64 ([4.3b](#43b-sealed-envelope-v2)).
A fully binary encoding (CBOR or Protobuf) was considered and not done:
messages are small, file data already travels as raw binary chunks (4.6),
and JSON keeps the protocol easy to debug.
