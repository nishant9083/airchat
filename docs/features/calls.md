# Calls (UI)

The screens and state around voice calls. The networking side is in
[transport/calls.md](../transport/calls.md).

## Files

| File | Role |
|---|---|
| `features/calls/call_state_provider.dart` | Call state machine, timer, ringtones, 60 s unanswered timeout |
| `features/calls/call_actions.dart` | `CallControl` / `CallActions`: accept (optionally voice only), reject, hang up, mute. The call screen, floating window, banner and system call screen all use it |
| `features/calls/system_call_ui.dart` | `SystemCallUi`: the phone's call screen. `CallKitSystemCallUi` (CallKit on iOS, full-screen incoming call on Android, via `flutter_callkit_incoming`), `NoSystemCallUi` elsewhere |
| `features/calls/system_call_bridge.dart` | `SystemCallBridge`: keeps the system call screen and the app's call state in step |
| `features/calls/call_event_listener.dart` | Applies signalling events to `callStateProvider` and logs the call when the other side ends or rejects it |
| `features/calls/call_peer.dart` | `CallPeer`: id and name of the other side, for the call screens |
| `features/calls/calling_screen.dart` | `CallScreen` (full-screen call), `DraggableOverlayWidget` (desktop floating window) and `CallButton`; both share accept, decline, mute, speaker and hang up |
| `features/calls/widgets/call_video_view.dart` | `CallVideoView` (one video stream on a native renderer) and `callStreamsProvider` (where the screen gets the streams) |
| `features/calls/widgets/call_media_badges.dart` | `callStatusLabel` (the status line) and `CallMediaBadges` (encryption, connection quality, audio error) |
| `features/calls/call_window.dart` | `CallWindow` / `callWindowProvider` (the desktop floating window: which call, where; hides itself when the call ends), `CallWindowLayer` (draws it above every page) and `presentCall` (call page or floating window, one rule for every caller) |
| `features/calls/widgets/call_overlay_widget.dart` | Banner shown above every screen during a call when the call screen is closed |

## States

```
idle ──startOutgoingCall──▶ calling ──acceptCall──▶ inCall ──endCall──▶ ended ──(2 s)──▶ idle
idle ──receiveIncomingCall─▶ ringing ──acceptCall──▶ inCall
calling ──60 s no answer──▶ ended (logged as an outgoing call with no duration; the callee is sent __CALL_END__)
```

## What the call screen shows

The status line comes from the call state, then from the media once the
call is answered (`callStatusLabel`):

| State | Shows |
|---|---|
| calling | Calling…, or Video calling… |
| ringing | Incoming call, or Incoming video call |
| inCall, media starting | Connecting… |
| inCall, media connected | the duration (mm:ss, from when the call was answered) |
| inCall, link lost | Reconnecting… |
| inCall, audio failed | No audio, plus the reason in a card (e.g. microphone permission off) |
| ended | Call ended (for 2 s, then the screen closes) |

Under it, `CallMediaBadges` shows:

- **Encryption:** "End-to-end encrypted" for WebRTC calls; "Not encrypted:
  the other device needs an update" for calls with 1.0/1.1 devices.
- **Connection:** good, fair or poor while connected, from the measured
  round-trip time and packet loss (see
  [transport/calls.md](../transport/calls.md#status-and-quality)).

The floating window on desktop shows the same as icons with tooltips.

The media status comes from `ConnectionService.callStatus` and is copied
into `CallStateProvider.media` by `CallEventListener`. Mute and speaker are
`CallStateProvider.setMuted` / `setSpeaker`, which forward to the active
call; the screens keep no state of their own.

## Video calls

The chat header has a video call button next to the voice call button.
A video call to a 1.0/1.1 device becomes a voice call, with a message
saying why.

- **Incoming:** Decline, **Voice only** (answer without sending your
  camera; you still see theirs) and Accept.
- **In the call:** the other side fills the screen and your camera sits in
  the top-right corner, mirrored. While their camera is off, or before
  their video arrives, their avatar shows, with "… turned their camera
  off" when they did.
- **Controls:** mute, camera on/off, switch camera (phones, while the
  camera is on), speaker (phones; video calls start on the loudspeaker)
  and hang up. The camera button only appears if this device opened a
  camera for the call.
- Text and buttons sit on dark gradients so they stay readable on any
  picture.
- On desktop, video calls open the full call screen instead of the small
  floating window.

## System call screen

On Android and iOS, an incoming call rings with the phone's own call
screen while AirChat is in the background: CallKit on iOS, a full-screen
incoming call (over the lock screen) on Android. In the foreground the
in-app banner rings instead, so it never rings twice. Turned off with
**Settings → Notifications and calls → Use the phone's call screen**.

`SystemCallBridge` keeps the two in step:

- **Shown** when the call starts ringing, if the setting is on and the
  app isn't in the foreground.
- **Answered** in the system screen: the app answers (`CallActions.accept`)
  and opens the call screen. Answered in the app: the system screen is
  marked connected.
- **Declined or ended** in the system screen: the app rejects or hangs up.
  The call ending anywhere removes the system screen, once.
- **Mute** follows both ways; the echo of a change is ignored.
- Taps for calls it didn't show, or that already ended, are ignored: the
  system reports an end back after being told to end, and that must not
  end the next call.

Calls stay out of the phone's Recents (there is no number to call back).
Missed calls are logged by AirChat, not by the system.

**Limits.** AirChat has no servers, so nothing can wake a suspended app:
the system screen rings only while AirChat is still running in the
background. On iOS that is shortly after leaving the app; on Android until
the system suspends it (a foreground service is planned in M5).

## Platform differences

- **Mobile:** starting a call opens `CallScreen`. The speaker button
  switches between earpiece and loudspeaker; switching back prefers a
  Bluetooth headset when one is connected.
- **Desktop:** starting a call shows the draggable overlay instead. There
  is no speaker button: audio follows the system output device.
- In every layout, while a call is active and the call screen is closed, the
  in-call banner (`_CallBannerHost` in `app/app.dart`) is shown at the top.
  Tapping it reopens the call screen. Leaving the call screen in any way
  (*Minimise*, the system Back button or gesture, Esc) marks it closed, so
  the banner always comes back; the call keeps going.

## Robustness

`CallEventListener` ignores end/reject events that arrive when no call is
active. v1.0 crashed on a late or duplicate `call_end`.

## Tests

`test/features/calls/call_window_test.dart`: the floating window shows for
a voice call and hides when the call ends, shows again for the next call
(1.1 kept it hidden if a call ended without the user closing it), *Hide*
brings the banner back, taps beside it reach the page, and it stays on
screen (bottom right by default, clamped when the app window shrinks).

`test/features/calls/system_call_bridge_test.dart`: shown only in the
background and with the setting on, accept/decline/end from the system
screen, answering in the app, removed once when the call ends, a late
system end not ending the next call, actions for calls it never showed,
mute both ways without echo, accept only while ringing.

`test/features/calls/call_screen_test.dart`: the status line for every
state, the encrypted and unencrypted badges, the failed-audio card, mute
and speaker going through the call state, no speaker button on desktop,
accept/decline while ringing, leaving with the system Back or *Minimise*
marking the screen closed while the call goes on (so the banner returns),
and the tap-target, label and contrast
guidelines. Video: camera controls, the avatar while the other camera is
off, no camera buttons when answered without a camera, the voice-only
answer, and the guidelines over the video layout. Native video rendering
isn't covered (needs a device).
