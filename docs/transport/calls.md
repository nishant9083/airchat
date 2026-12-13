# Voice calls

> **Status:** works, but it's a prototype. The audio is **not encrypted**
> and has no echo cancellation, jitter buffer or packet-loss handling. M4
> replaces it with WebRTC. Don't build new features on it.

## Signalling

Calls are negotiated with ordinary encrypted chat messages of type `call`
(see [protocol](protocol.md#23-encrypted-messages-chat_msg)):

```
Caller                                   Callee
  │── __CALL_INVITE__ ─────────────────────▶│  ringing (notification if backgrounded)
  │◀──────────────────── __CALL_ACCEPT__ ───│  both start audio
  │◀════════ UDP audio (port 5555) ════════▶│
  │── __CALL_END__ (or REJECT) ────────────▶│  both stop audio, call logged
```

| Code | Role |
|---|---|
| `ConnectionService.sendCallInvite/Accept/Reject/End` | sends signalling messages |
| `ConnectionService.listenForCallEvents` | turns incoming signalling into `callEvents` and starts/stops audio through `CallAudio` (`LanCallAudio` in the app, a fake in tests) |
| `CallEventListener` (`features/calls/`) | applies those events to `CallStateProvider` and logs the call |
| `CallStateProvider` | state machine `idle → calling/ringing → inCall → ended → idle`, ringtones, 60 s unanswered timeout |

`CallStateProvider.recordCallLog()` stores the call through
`ChatService.recordCall`: a message with `kind = call`, body
`Incoming`/`Outgoing` and `call_duration` (`mm:ss`) if it was answered.

## Audio

`LanCallService` (`transport/calls/lan_call_service.dart`):

- records 16-bit PCM with `record` (44.1 kHz) and sends each chunk as a UDP
  datagram to the peer's IP on port 5555,
- receives on port 5555 and plays through a `just_audio`
  `StreamAudioSource` that adds a streaming WAV header.

## Known problems

- No encryption: anyone on the network can listen in.
- About 1.4 Mbit/s of uncompressed audio.
- No echo cancellation, so speakerphone causes feedback.
- No jitter buffer or loss handling, so audio breaks up on busy Wi-Fi.
- Speaker and earpiece switching is incomplete.
- Fixed port 5555: only one call at a time, and it collides with other
  software using that port.

## Plan (M4)

Use `flutter_webrtc` and send WebRTC offers, answers and ICE candidates
over the existing encrypted TCP connection. On a LAN, host candidates are
enough, so no STUN/TURN servers are needed. This brings Opus, echo
cancellation, noise suppression, a jitter buffer, DTLS-SRTP encryption and
video.
