# Transport overview

The transport finds other AirChat devices on the same network and exchanges
encrypted messages and files with them. It lives in `lib/transport/` and
uses `dart:io` sockets directly, so it is identical on every platform.

| Concern | Mechanism | Port |
|---|---|---|
| Discovery | UDP broadcast every 2 s | **40401/udp** |
| Messages and files | One TCP connection per peer | **40402/tcp** (setting `tcpPort`) |
| Voice calls | Raw UDP audio, see [calls](calls.md) | **5555/udp** |

The exact bytes on the wire are specified in [protocol.md](protocol.md).

## Main types

| Type | File | Role |
|---|---|---|
| `LanConnectionService` | `transport/lan/lan_connection_service.dart` | Singleton that runs discovery, the TCP server and all connections |
| `_PeerConnection` | same file | One socket plus its crypto session, incoming file and outgoing file queue |
| `_IncomingFile` | same file | A file being received: temp file, output path, byte count |
| `FrameDecoder` / `encodeFrame` | `transport/lan/frame_codec.dart` | Splits the TCP byte stream into frames, and builds frames |
| `PeerCryptoSession` | `core/crypto/peer_crypto_session.dart` | Keys and AES-GCM for one connection |
| `DeviceIdentity` | `core/crypto/device_identity.dart` | This install's Ed25519 identity key; signs v2 handshakes |
| `PeerTrust` | `transport/peer_trust.dart` | Decides whether to accept a peer's identity key (the app plugs in `DbPeerTrust`) |
| `ConnectionService` | `transport/connection_service.dart` | Static facade the UI calls; also handles call signalling |

## Discovery

`startDiscovery()` binds UDP port 40401 with broadcast enabled, then every
2 seconds sends `{"type":"discovery","userId","name","port"}` to the
subnet broadcast address. When it stops, it sends `{"type":"off",…}` so other
devices remove it immediately.

Received packets update `discoveredPeers` (a `ValueNotifier<List<LanPeer>>`).
Packets from our own `userId` and IP are ignored, as are malformed packets.

**Current limitations** (fixed in M2):
- The broadcast address assumes a `/24` subnet (`a.b.c.255`).
- Only the first non-loopback IPv4 interface is used. A VPN or virtual
  adapter can be picked instead of Wi-Fi.
- No IPv6, no mDNS, and no reaction to network changes beyond restarting
  discovery when the app resumes.
- On Android, broadcast reception can be unreliable without a
  `WifiManager.MulticastLock`.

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
                   ─▶ _register(conn) ─▶ connectedPeerIds + peerConnectedStream
                   ─▶ v2: start keepalive
        │
        ▼
CHAT_MSG / FILE_* / PING / PONG handled until the socket closes or errors
        │
        ▼
_close(conn) ── stop keepalive, abort partial file, remove from
                connectedPeerIds, destroy socket
```

Security setup happens once at startup:
`ConnectionService.configureSecurity(identity:, trust:)` gives the service
the identity key and the trust store. Without an identity (as in most
transport tests) the service speaks only v1.

A chat opens a connection with `ConnectionService.connectToDevice(userId)`.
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
peer appears in discovery (every announce counts) and isn't connected or
connecting, the service connects to it, at most once every 5 seconds
(`reconnectInterval`). `peerConnectedStream` then tells `ChatService` to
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

1. Transfers to the same peer go through `conn.fileQueue`, one at a time.
   The protocol has a single "current incoming file" per connection, so two
   files at once would mix their data.
2. The whole file is read and encrypted as **one** AES-GCM message (on a
   background isolate above 2 MiB). This is the v1 format; M2 switches to
   chunked streaming so large files don't need to fit in memory.
3. `FILE_HEADER`, then 64 KiB `FILE_DATA` frames, then `FILE_END`. After each
   chunk the sender awaits `socket.flush()`, so memory use is bounded and
   progress reflects what has actually been sent.

### Receiving files

On `FILE_HEADER` the receiver:
- validates the header,
- creates a unique temp file `airchat_<uuid>.part` in the system temp folder,
- picks the output path with `uniqueFilePath()` inside
  `<files dir>/received_files/`. **The sender's file name is sanitised**,
  so names like `../../x` cannot escape that folder,
- emits a `fileEventStream` event (`ChatService` creates the message).

On `FILE_END` it checks the byte count, decrypts (authenticating the whole
file), writes the output and deletes the temp file. A failed or tampered
transfer leaves no output file and reports `TransferStatus.failed`.

## Progress events

`fileTransferProgressStream` emits `{"id", "progress": 0.0–1.0 | null, "status"}`
with status codes from `TransferStatus` (`transport/transfer_progress.dart`):

| Code | Meaning |
|---|---|
| 1 | success |
| 2 | failed |
| 3 | in progress |
| 4 | cancelled (not produced yet) |

In-progress events are emitted at most every 100 ms per transfer; the
final event is always emitted. `ChatService` saves them to the message.
See [storage](../data/storage.md#writing-chatservice).

## Testing

Both test files run the real service on loopback against a fake peer
(`test/transport/lan/fake_peer.dart`) that speaks the protocol:

- `lan_connection_service_test.dart` (v1): handshake, sender binding, two
  simultaneous peers, outgoing encryption, files sent in a single burst,
  hostile file names, tampering and disconnects.
- `lan_protocol_v2_test.dart`: signed handshake verified both ways, forged
  signature, changed key, downgrade to v1, a v1 peer still connecting,
  connection rebinding, receipts in both directions, ping/pong, keepalive
  timeout and auto-connect.

## Related

- [Wire protocol](protocol.md)
- [Encryption](../security/encryption.md)
- [Threat model](../security/threat-model.md)
