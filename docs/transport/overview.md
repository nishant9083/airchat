# Transport overview

The transport finds other AirChat devices on the same network and exchanges
encrypted messages and files with them. It lives in `lib/transport/` and
uses `dart:io` sockets directly, so it is identical on every platform.

| Concern | Mechanism | Port |
|---|---|---|
| Discovery | UDP broadcast every 2 s on every interface, and mDNS (`_airchat._tcp`); see [discovery](discovery.md) | **40401/udp**, 5353/udp (mDNS) |
| Messages and files | One TCP connection per peer | **40402/tcp** (setting `tcpPort`) |
| Voice calls | WebRTC (DTLS-SRTP) with v2 devices; raw UDP audio with 1.0/1.1, see [calls](calls.md) | ephemeral UDP (WebRTC); **5555/udp** (old) |

The exact bytes on the wire are specified in [protocol.md](protocol.md).

## Main types

| Type | File | Role |
|---|---|---|
| `LanConnectionService` | `transport/lan/lan_connection_service.dart` | Singleton that runs discovery, the TCP server and all connections |
| `_PeerConnection` | same file | One socket plus its crypto session, incoming files, outgoing file queue and chunk worker |
| `_IncomingFile` | same file | A v1 file being received: temp file, output path, byte count |
| `_FileTransferV2` / `_IncomingFileV2` | `transport/lan/file_transfer_v2.dart` (part of the service) | v2 file transfer: offer, accept, chunks, resume |
| `ChunkCipher` / `ChunkCipherWorker` | `transport/lan/files/chunk_cipher.dart` | Seals and opens 64 KiB chunks, on a background isolate |
| `FileChunk` | `transport/lan/files/file_frames.dart` | The binary `FILE_CHUNK` payload |
| `PartialStore` | `transport/lan/files/partial_store.dart` | Unfinished downloads in `.partial/`, for resume |
| `FrameDecoder` / `encodeFrame` | `transport/lan/frame_codec.dart` | Splits the TCP byte stream into frames, and builds frames |
| `PeerCryptoSession` | `core/crypto/peer_crypto_session.dart` | Keys and AES-GCM for one connection |
| `DeviceIdentity` | `core/crypto/device_identity.dart` | This install's Ed25519 identity key; signs v2 handshakes |
| `PeerTrust` | `transport/peer_trust.dart` | Decides whether to accept a peer's identity key (the app plugs in `DbPeerTrust`) |
| `ConnectionService` | `transport/connection_service.dart` | The app's transport, from `connectionServiceProvider`: wraps one `LanConnectionService`, reads settings, looks peers up by id, and handles call signalling |

## Discovery

UDP broadcast, mDNS and direct connections all feed one list,
`discoveredPeers`, with one entry per device; devices that stop announcing
expire after 10 seconds. Details, platform notes and troubleshooting are on
the [discovery](discovery.md) page.

## Connections

### Lifecycle

```
connectToPeer(peer) / incoming accept
        │
        ▼
_run(conn) ── create PeerCryptoSession, send CONN_INIT
        │
        ▼  await for each frame (strictly one at a time)
CONN_INIT received ─▶ remember peerId, pick v1 or v2, send KEY_HANDSHAKE
                      (v2: ephemeral key signed with the identity key)
KEY_HANDSHAKE recv ─▶ v2: verify signature ─▶ trust.check ─▶ derive key
                   ─▶ v1: _register(conn)   v2: send READY, wait for the peer's
READY recv (v2)    ─▶ decrypt check ─▶ _register(conn) ─▶ start keepalive
_register          ─▶ connectedPeerIds + peerConnectedStream
        │
        ▼
CHAT_MSG / FILE_* / PING / PONG handled until the socket closes or errors
        │
        ▼
_close(conn) ── stop keepalive, abort v1 file, pause v2 files (kept for
                resume), interrupt waiting senders, stop chunk worker,
                remove from connectedPeerIds, destroy socket
```

Security setup happens once at startup:
`connection.configureSecurity(identity:, trust:)` gives the service
the identity key and the trust store. Without an identity (as in most
transport tests) the service speaks only v1.

A chat opens a connection with `connection.connectToDevice(userId)`;
**Connect by address** uses `connectToAddress(host, port)` (see
[discovery](discovery.md#direct)).
The other device accepts it on its TCP server (`startServer()`, called once
from the home screen).

### Frames are processed one at a time

`_run` uses `await for` over the decoded frame stream, so a frame finishes
processing (including any `await`) before the next one starts, and the
socket is paused meanwhile. v1.0 used an `async` callback in
`socket.listen`, which doesn't wait: file data could be handled before its
header had finished creating the output file, and was silently lost.

### A peer is "connected" only after the handshake

`connectedPeerIds` and `connectedPeers` include a peer only once its keys
are derived. Before that, sending would fail, so the UI doesn't offer it.
`ConnectionStateProvider` listens to `connectedPeerIds`, so status labels
update immediately.

### Keepalive (v2)

On a v2 connection each side sends `PING` every 15 s
(`keepAliveInterval`) and closes the connection if nothing at all arrived
for 45 s (`keepAliveTimeout`). TCP alone can take many minutes to notice a
peer that vanished (Wi-Fi off, phone asleep), and until then messages would
be "sent" into a dead socket.

### Auto-reconnect

`setWanted(peerId, wanted: true)` asks the service to keep a peer
connected. `ChatService` does this while the peer has queued messages
(see [storage](../data/storage.md#writing-chatservice)). Whenever a wanted
peer is sighted (every announce counts), and every 5 seconds through a
timer, the service connects to it if it isn't connected or connecting, at
most once every 5 seconds (`reconnectInterval`). The timer uses the peer's
last known address when discovery doesn't currently list it (see
[discovery](discovery.md#reconnecting)). `peerConnectedStream` then tells `ChatService` to
flush the outbox.

### Duplicate connections

If both devices connect to each other at the same moment, there are two
sockets. Both sides keep the connection **opened by the device with the
smaller `userId`** (plain string comparison) and close the other one. Both
devices make the same choice without talking to each other. v1.0 could
close both.

## Sending

### Messages

`sendMessage(id, peer, text, type)` builds
`{"type","from","name","message","timestamp": id}`, encrypts it with the
connection's session and sends one `CHAT_MSG` frame. It throws a
`StateError` if the peer isn't connected; `ChatService` then keeps the
message queued.

`sendReceipt(peerId, status, ids)` sends a delivery or read receipt the
same way, but only on v2 connections. Incoming receipts go to
`receiptEventStream`, never to `messageEventStream`.

### Files

`sendFile(id, peer, path)`:

Transfers to the same peer go through `conn.fileQueue`, one at a time. The
protocol has a single "current incoming file" per connection, so two files
at once would mix their data. The connection's protocol picks the format.

**v2** (`_transmitFileV2`,
[protocol 4.6](protocol.md#46-file-transfer-v2)):

1. Send an encrypted `FILE_OFFER` and wait up to 30 s for `FILE_ACCEPT`.
   Its offset says where to start (0, or where an earlier attempt stopped).
   `done` means the receiver already has the file.
2. Read 64 KiB, seal it on the connection's `ChunkCipherWorker`, send a
   `FILE_CHUNK`, await `socket.flush()`, and repeat. Only one chunk is in
   memory at a time.
3. Wait up to 60 s for the receiver's `FILE_ACCEPT` with `done`. Only then
   is the transfer a success.
4. If the connection closes at any point, the transfer is reported
   `paused` and `sendFile` throws `TransferInterrupted`. `ChatService`
   keeps it queued and sends it again on the next connection, which resumes
   it.

**v1** (`_transmitFile`): the whole file is read and encrypted as **one**
AES-GCM message (on a background isolate above 2 MiB). Then `FILE_HEADER`,
64 KiB `FILE_DATA` frames, and `FILE_END`, awaiting `socket.flush()` after
each frame.

### Receiving files

**v2.** On `FILE_OFFER` the receiver validates it (a malformed offer closes
the connection) and looks in `PartialStore` for the same sender and id:

- a "done" marker: it answers `done`, and nothing is sent again;
- a partial with the same size and fingerprint: it keeps the whole chunks
  and answers with their length;
- otherwise: it starts a new partial, with the output path chosen (and
  sanitised) as for v1.

It emits a `fileEventStream` event each time, and `ChatService` ignores the
repeat. Each chunk must arrive in order, decrypt, and have the right
length. Then it is appended to the `.part` file. The last chunk moves the
file into its media folder (renaming it if the name was taken meanwhile),
leaves a done marker and confirms with `FILE_ACCEPT` `done`. A bad chunk
deletes the partial, reports `failed` and sends `FILE_CANCEL`. A closed
connection reports `paused` and keeps the partial.

**v1.** On `FILE_HEADER` the receiver:
- validates the header,
- creates a unique temp file `airchat_<uuid>.part` in the system temp folder,
- picks the output path with `uniqueFilePath()` inside the media folder
  for its `fileType` (`<files dir>/Media/AirChat Images/` and so on; see
  [media folders](../data/storage.md#media-folders)). **The sender's file
  name is sanitised**, so names like `../../x` cannot escape that folder,
- emits a `fileEventStream` event (`ChatService` creates the message).

On `FILE_END` it checks the byte count, decrypts (authenticating the whole
file), writes the output and deletes the temp file. A failed or tampered
transfer leaves no output file and reports `TransferStatus.failed`.

## Progress events

`fileTransferProgressStream` emits `{"id", "progress": 0.0–1.0 | null, "status"}`
(plus `filePath` on a v2 receive's final event) with status codes from `TransferStatus` (`transport/transfer_progress.dart`):

| Code | Meaning |
|---|---|
| 1 | success |
| 2 | failed |
| 3 | in progress |
| 4 | cancelled (not produced yet) |
| 5 | paused (connection dropped; resumes on reconnect) |

In-progress events are emitted at most every 100 ms per transfer; the
final event is always emitted. `ChatService` saves them to the message.
See [storage](../data/storage.md#writing-chatservice).

## Testing

The test files run the real service on loopback, against a fake peer
(`test/transport/lan/fake_peer.dart`) that speaks the protocol, or against
a second real instance (`LanConnectionService()`):

- `lan_connection_service_test.dart` (v1): handshake, sender binding, two
  simultaneous peers, outgoing encryption, files sent in a single burst,
  hostile file names, tampering and disconnects.
- `lan_protocol_v2_test.dart`: signed handshake verified both ways, forged
  signature, changed key, downgrade to v1, a v1 peer still connecting,
  connection rebinding, receipts in both directions, ping/pong, keepalive
  timeout and auto-connect.
- `file_transfer_v2_test.dart`: two real instances stream files (including
  empty ones), resume after a dropped connection, skip a file already saved,
  start over when the source changed, and still use v1 with a v1 peer. A
  hostile fake peer tries path traversal and reordered, skipped and early
  last chunks, plus a bad offer.
- `test/transport/connection_service_test.dart`: `ConnectionService` over two
  real transports: lookups, sends to unknown peers, call signalling with a
  fake `CallAudio`.
- `files/`: the chunk cipher (tampering, wrong position, wrong key, the
  worker), the `FILE_CHUNK` format and `PartialStore`.

## Related

- [Discovery](discovery.md)
- [Wire protocol](protocol.md)
- [Encryption](../security/encryption.md)
- [Threat model](../security/threat-model.md)
