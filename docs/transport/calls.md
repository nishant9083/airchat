# Voice calls

Calls between two devices on protocol v2 (AirChat 1.2 and later) use
**WebRTC**: Opus audio with echo cancellation, noise suppression, a jitter
buffer and **DTLS-SRTP encryption**. Calls with a 1.0/1.1 device still use
the old raw-PCM audio, which is unencrypted.

## Signalling

Call control (invite, accept, reject, end) is unchanged: encrypted chat
messages of type `call` that every version understands (see
[protocol](protocol.md#23-encrypted-messages-chat_msg)). With a v2 peer,
WebRTC's offer, answer and ICE candidates follow as `call_signal`
messages ([protocol 4.8](protocol.md#48-call-signalling-webrtc)):

```
Caller                                   Callee
  │── __CALL_INVITE__ (id = call id) ─────▶│  ringing
  │                                         │  accept: start WebRTC (waits for offer)
  │◀──────────────────── __CALL_ACCEPT__ ───│
  │  start WebRTC, create offer             │
  │── call_signal offer ───────────────────▶│  answer
  │◀─────────────────── call_signal answer ─│
  │◀══ call_signal ice (both ways) ════════▶│
  │◀════════ SRTP audio (UDP, any port) ═══▶│
  │── __CALL_END__ (or REJECT) ────────────▶│  both close WebRTC, call logged
```

Both sides use the invite's message id as the call id. Signals for another
call or from another peer are ignored; an offer that arrives before the
callee has started (it can overtake the accept) is kept and replayed.

| Code | Role |
|---|---|
| `ConnectionService` | sends call control, routes `call_signal`s, picks the media per peer (`callsEncryptedWith`), `setCallMuted`, `setCallSpeaker`, `endCallAudio` |
| `CallMedia` (`transport/calls/call_media.dart`) | the media interface: `WebRtcCallMedia` for v2, `LegacyCallMedia` for 1.0/1.1 |
| `WebRtcCallMedia` | the signalling state machine: offer/answer, queued candidates, early signals (bounded) |
| `RtcSession` / `FlutterRtcSession` (`rtc_session.dart`) | the WebRTC peer connection behind an interface, so the state machine is tested with a fake |
| `CallEventListener`, `CallStateProvider` (`features/calls/`) | UI state, ringtones, 60 s timeout, call log |

If the media can't start (microphone permission refused, no device),
`callEvents` emits `call_media_failed` and the call stays up without
audio.

## Why it is secure

The SDP carries each side's DTLS certificate fingerprint. It travels inside
the connection that is encrypted and **authenticated by the devices'
identity keys** (protocol 4.2), so nobody on the network can substitute
their own fingerprint: the SRTP keys are bound to the verified devices.
Verify the security code (or scan QR codes) once to rule out an attacker
present at the very first connection.

## Status and quality

`CallMedia.status` reports a `CallMediaStatus` (`call_status.dart`):

- `link`: connecting, connected, reconnecting (ICE disconnected, often
  recovers by itself) or failed (with a readable `error`).
- `encrypted`: true for WebRTC, false for the old audio.
- `quality`: every 2 s `WebRtcCallMedia` reads the WebRTC stats. Round-trip
  time comes from the active candidate pair (or the remote-inbound RTP
  report), loss from the inbound audio packets since the last reading.
  Poor: RTT over 400 ms or loss over 8 %. Fair: over 150 ms or 2 %.
  Otherwise good.

`ConnectionService.callStatus` forwards the active call's status, turns a
failed start into a failed status ("Microphone access is turned off for
AirChat" or "Could not start the call audio") and goes back to null when
the call ends.

## Audio routing

`setCallSpeaker(true)` routes to the loudspeaker; `false` goes back to the
earpiece, or to a Bluetooth headset when one is connected
(`Helper.setSpeakerphoneOnButPreferBluetooth`). On desktop the system's
output device is used and the call UI has no speaker button.

## Network

No STUN or TURN servers are configured: both devices share a network, so
host candidates are enough and nothing leaves the LAN. The audio uses
ephemeral UDP ports chosen by WebRTC; port 5555 is only used for calls with
1.0/1.1 devices.

## Old audio (1.0/1.1 peers)

`LanCallService` (`lan_call_service.dart`) records 16-bit PCM and sends it
as UDP datagrams to port 5555: unencrypted, ~1.4 Mbit/s, no echo
cancellation or jitter buffer. Kept only until those devices update.

## Tests

- `test/transport/calls/webrtc_call_media_test.dart`: offer/answer order,
  candidates before the remote description, an offer before start,
  signals from the wrong peer or call, malformed signals, duplicate offers,
  bounded early signals, mute and stop, failing start, status and quality
  from the stats.
- `test/transport/calls/call_status_test.dart`: stats parsing and the
  quality thresholds.
- `test/transport/connection_service_test.dart`: invite → accept → end over
  two real transports, call ids and roles, mute/speaker routing,
  `call_signal`s reach the media and not the chat, the status following
  the media and clearing at the end, a failed start becoming a failed
  status.

Not covered automatically: real audio between two devices (needs a device
test).

## Next (M4)

Video calls on the same signalling, then the system call UI (CallKit on
iOS, the telecom framework on Android).
