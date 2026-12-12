# Calls (UI)

The screens and state around voice calls. The networking side is in
[transport/calls.md](../transport/calls.md).

## Files

| File | Role |
|---|---|
| `features/calls/call_state_provider.dart` | Call state machine, timer, ringtones, 60 s unanswered timeout |
| `features/calls/call_event_listener.dart` | Applies signalling events to `callStateProvider` and logs the call when the other side ends or rejects it |
| `features/calls/call_peer.dart` | `CallPeer`: id and name of the other side, for the call screens |
| `features/calls/calling_screen.dart` | Full-screen call UI (mute, speaker, end) |
| `features/calls/call_overlay_service.dart` | Draggable floating call window used on desktop |
| `features/calls/widgets/call_overlay_widget.dart` | Banner shown above every screen during a call when the call screen is closed |

## States

```
idle ──startOutgoingCall──▶ calling ──acceptCall──▶ inCall ──endCall──▶ ended ──(2 s)──▶ idle
idle ──receiveIncomingCall─▶ ringing ──acceptCall──▶ inCall
calling ──60 s no answer──▶ ended (logged as an outgoing call with no duration; the callee is sent __CALL_END__)
```

## Platform differences

- **Mobile:** starting a call opens `CallScreen`.
- **Desktop:** starting a call shows the draggable overlay instead.
- In every layout, while a call is active and the call screen is closed, the
  in-call banner (`_CallBannerHost` in `app/app.dart`) is shown at the top.

## Robustness

`CallEventListener` ignores end/reject events that arrive when no call is
active. v1.0 crashed on a late or duplicate `call_end`.
