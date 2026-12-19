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

## Reconnecting a call

Once a call has connected, losing the media path is never final:

- **The link status** goes to *reconnecting*, also when WebRTC reports
  *failed* (only a call that never connected shows *failed*).
- **ICE restart.** Every 5 s while not connected, and as soon as the
  encrypted connection to the peer is back, `WebRtcCallMedia` tries again.
  The caller creates a new offer with fresh ICE credentials
  (`RtcSession.restartOffer`) and sends it as a `call_signal` `offer` with
  `restart: true`; the callee answers it (`restart: true` on the answer),
  and new candidates follow. New addresses after a network change are
  picked up this way. The callee doesn't create offers (no glare): it
  sends a `restart` signal asking the caller to restart. A failed attempt
  (the peer unreachable) just waits for the next one.
- **The connection stays wanted.** `ConnectionService` keeps the call's
  peer "wanted" from the invite to the end, so the transport reconnects to
  it by itself every 5 s ([discovery](discovery.md)), even if the chat
  isn't open. On reconnection (`peerConnected`) it calls
  `CallMedia.onPeerReconnected`.
- **Giving up** is the call layer's choice: `CallStateProvider` ends a call
  that stays reconnecting for 60 s.

**Ends that can't be sent.** `sendCallEnd` and `sendCallReject` never
throw. If the peer is unreachable the end is queued (one per peer, kept
10 minutes, the peer kept wanted meanwhile) and sent once it reconnects,
after a 1-second pause so a duplicate connection opened by both sides at
once has been closed. Ends and rejects carry `call` (the call id); a
receiver ignores one that doesn't name its current call with that peer, so
a late end can't end a newer call.

**Lost while ringing.** When the connection to the peer of a ringing or
calling call drops, `callEvents` emits `call_peer_lost`; after a 3-second
grace (the connection may come straight back) the ringing call ends.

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

## Video calls

`sendCallInvite(..., video: true)` adds `video: true` to the invite when the
peer speaks v2; with a 1.0/1.1 device the call silently becomes voice (the
`call_outgoing` event says which, and the UI tells the user).
`sendCallAccept(..., camera: false)` answers a video call without sending
this device's camera; the other side's video is still shown.

`FlutterRtcSession.create(video:, camera:)`:

- Asks for the camera permission on phones, then opens the front camera at
  up to 720p/30 fps. WebRTC lowers resolution and frame rate by itself when
  the network or CPU can't keep up.
- If the camera is refused, missing or busy, the call carries on with voice
  and the other side's video (`hasCamera` false; a `camera` `on: false`
  signal tells the other side).
- A caller without a camera adds a receive-only video transceiver, so it
  still gets the other side's picture.

`WebRtcCallMedia` adds to the status: `video`, `localCamera`,
`cameraAvailable`, `remoteCamera` (from `camera` signals) and `remoteVideo`
(the remote stream arrived). Video calls start on the loudspeaker.
`setCamera` turns the camera track on or off and signals it; `switchCamera`
swaps front and back. `ConnectionService.callLocalStream` /
`callRemoteStream` give the streams to the call screen.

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

`LanCallService` (`lan_call_service.dart`), owned by `LegacyCallMedia` and
created on the first call with an old device, records 16-bit PCM and sends it
as UDP datagrams to port 5555: unencrypted, ~1.4 Mbit/s, no echo
cancellation or jitter buffer. Kept only until those devices update.

## Tests

- `test/transport/calls/webrtc_call_media_test.dart`: recovery (the
  caller restarts a lost call and the callee answers, the callee asks for
  a restart, attempts wait while the peer is unreachable and resume on
  reconnection, a plain second offer and a restart offer from the callee
  are ignored, a call that never connected shows failed), offer/answer order,
  candidates before the remote description, an offer before start,
  signals from the wrong peer or call, malformed signals, duplicate offers,
  bounded early signals, mute and stop, failing start, status and quality
  from the stats, video calls (both cameras, answered without a camera,
  camera on/off reaching the other side, remote stream, camera signals
  ignored in voice calls or when malformed).
- `test/transport/calls/call_status_test.dart`: stats parsing and the
  quality thresholds.
- `test/transport/connection_service_test.dart`: invite → accept → end over
  two real transports, call ids and roles, mute/speaker routing,
  `call_signal`s reach the media and not the chat, the status following
  the media and clearing at the end, a failed start becoming a failed
  status, video invites (flag on both sides, voice-only answer, camera
  controls) and the fallback to voice with a 1.0/1.1 device, including a
  forged video flag from one; a reject naming the call, a late end for an
  older call ignored, a dropped peer reported as `call_peer_lost`, an end
  sent while unreachable delivered after reconnecting, and the media told
  about the reconnection.

Not covered automatically: real audio between two devices (needs a device
test).

## Next (M4)

The system call UI: CallKit on iOS, the telecom framework on Android.
Turning a voice call into a video call mid-call (renegotiation) is not
supported yet: start a video call instead.
