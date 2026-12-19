# Calls (UI)

The screens and state around voice calls. The networking side is in
[transport/calls.md](../transport/calls.md).

## Files

| File | Role |
|---|---|
| `features/calls/call_state_provider.dart` | Call state machine, timer, ringtones, 60 s unanswered timeout (both ways), ending a call that stays disconnected for 60 s, why a call ended (`endReason`) |
| `features/calls/call_actions.dart` | `CallControl` / `CallActions`: accept (optionally voice only), reject, hang up, mute. The call screen, floating window, banner and system call screen all use it. Hanging up and declining always turn the microphone and camera off, even when the other side can't be told |
| `features/calls/system_call_ui.dart` | `SystemCallUi`: the phone's call screen. `CallKitSystemCallUi` (CallKit on iOS, full-screen incoming call on Android, via `flutter_callkit_incoming`), `NoSystemCallUi` elsewhere |
| `features/calls/system_call_bridge.dart` | `SystemCallBridge`: keeps the system call screen and the app's call state in step |
| `features/calls/call_event_listener.dart` | Applies signalling events to `callStateProvider`, logs the call when the other side ends or rejects it, and stops a ringing call when the other device drops off |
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
calling ──60 s no answer──▶ ended "No answer" (logged as an outgoing call with no duration; the callee is sent __CALL_END__)
ringing ──60 s no answer──▶ ended "Missed call" (logged as missed)
calling/ringing ──other device gone (3 s grace)──▶ ended
inCall ──disconnected for 60 s──▶ ended "Call ended: connection lost" (logged with its duration; the other side is sent __CALL_END__)
```

A new call is never reset by the previous one's 2-second "ended" pause.

## What the call screen shows

The status line comes from the call state, then from the media once the
call is answered (`callStatusLabel`):

| State | Shows |
|---|---|
| calling | Calling…, or Video calling… |
| ringing | Incoming call, or Incoming video call |
| inCall, media starting | Connecting… |
| inCall, media connected | the running time (`0:42`, `12:05`, `1:02:05`, from when the call was answered) |
| inCall, link lost | Reconnecting… (keeps trying; see [When the network drops](#when-the-network-drops)) |
| inCall, audio never started | No audio, plus the reason in a card (e.g. microphone permission off) |
| ended | Call ended, or why: No answer, Missed call, Call ended: connection lost, … is no longer reachable (for 2 s, then the screen closes) |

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
- **In the call** (`widgets/video_call_stage.dart`, like WhatsApp): the
  other side fills the screen and your camera sits in a tile, mirrored.
  While their camera is off, or before their video arrives, their avatar
  shows, with "… turned their camera off" when they did.
  - **Tap the tile** to swap which side is big; tap again to swap back.
    Both views keep their native renderers while they trade places, and
    the change animates.
  - **Drag the tile** anywhere; it snaps to the nearest corner (a flick
    throws it). It stays clear of the bars while they show.
  - **Tap the big picture** to hide or show the name, badges and buttons.
    They also fade out by themselves 5 seconds after the last touch, while
    the other side's video is showing (never while it is off, or during
    reconnecting).
  - **Double-tap the big picture** to switch between filling the screen
    and showing the whole picture (useful for a landscape picture on a
    portrait phone).
  - A small **muted** badge sits on your tile while you are muted, so it
    shows even with the buttons hidden.
- **Picture-in-picture (Android 8+):** while the video call screen is
  open, pressing Home or switching apps keeps the call in a small floating
  window showing the big picture only (no tile or buttons). A **Picture in
  picture** button in the top bar does the same. Android 12+ enters it with
  the system animation; older versions enter it when you leave the app.
  Tapping the window returns to the call. Minimise (back to the chat)
  doesn't use it, and voice calls never do. Native side: `MainActivity.kt`
  (`airchat/pip`); Dart side: `picture_in_picture.dart`. Not on iOS yet
  (needs a separate video-call controller) or desktop (the floating call
  window covers it).
- **Controls:** mute, camera on/off, switch camera (phones, while the
  camera is on), speaker (phones; video calls start on the loudspeaker)
  and hang up, as small round icons (48 dp) in one dark rounded bar at the
  bottom, like WhatsApp; their names are tooltips and screen-reader
  labels. On a very narrow screen the bar shrinks rather than wrap. The
  camera button only appears if this device opened a camera for the call.
- **The tile never covers the buttons:** while the bar shows, the tile's
  corners sit above it (and below the top bar); when the controls fade
  out, the tile slides back to the screen edge, and up again when they
  return.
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

Elsewhere (desktop, or with the setting off) a call that rings while
AirChat is in the background shows a notification. Tapping it brings
AirChat to the front and, while the call still rings, opens it (the call
screen or the floating window). See [chat](chat.md#notifications).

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

## When the network drops

| What happens | What you see |
|---|---|
| A short blip (a few seconds) | Reconnecting…, then the call carries on. WebRTC often recovers by itself; if not, the call link is restarted. |
| A longer drop, or an address change (other Wi-Fi, router restart) | Reconnecting… while both devices keep trying. When both are back on the network, the encrypted connection comes back by itself (the other device is kept "wanted" for the whole call), and the call link is restarted over it: the call resumes without redialling. |
| Still not back after 60 s | The call ends on this side with *Call ended: connection lost* and is logged with its duration. The other device is told when it reconnects (if it hasn't given up already). |
| You hang up or decline while the other device is unreachable | The microphone and camera turn off at once. The other device is told the call ended as soon as it reconnects (within 10 minutes), so it never stays stuck. |
| The connection drops while it's ringing | The receiving phone stops ringing (logged as missed); the caller's screen ends with "… is no longer reachable". |
| Nobody answers | The caller gives up after 60 s ("No answer"); the receiving phone also stops after 60 s ("Missed call"), even if the caller's end never arrived. |

The networking side is in
[transport/calls.md](../transport/calls.md#reconnecting-a-call).

## Robustness

`CallEventListener` ignores end/reject events that arrive when no call is
active, or that are for another peer. v1.0 crashed on a late or duplicate
`call_end`. `ConnectionService` only passes on an end that names the
current call, so a late one can't end the next call.

## Tests

`test/features/calls/call_state_provider_test.dart`: a call that stays
disconnected ends by itself (with its reason and log entry, telling the
other side and turning the media off), one that comes back carries on, a
call whose media never started doesn't end by itself, an unanswered
incoming call stops and is missed, an answered one doesn't time out, the
previous call's end doesn't clear the next call, and hanging up or
declining turns the media off even when the other side can't be told.

`test/features/calls/call_screen_test.dart` also checks the video call's
buttons are small and in one row, with the tile kept above them.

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
answer, the guidelines over the video layout, and picture-in-picture
(allowed only while a video call is on screen, the button, nothing but
the picture while it is active). `video_call_stage_test.dart`: the tile
in its corner, tap to swap without recreating either view, drag and snap
to a corner, tap and double-tap on the big picture, no tile without a
camera (and swapping back when it goes off). Native video rendering and
the system picture-in-picture window aren't covered (need a device).
