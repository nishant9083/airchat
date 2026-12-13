# Changelog

All notable changes to AirChat. Versions follow `pubspec.yaml`.

## Unreleased: platforms and release (M5, in progress)

### Added
- **Android: stays reachable in the background.** A foreground service
  with an ongoing notification ("Connected to 2 devices") keeps AirChat
  running so messages and calls arrive while it's in the background. It
  stops when the app is swiped away. On by default; *Settings → Stay
  reachable in the background* turns it off.
- **Android: battery optimisation hint** in Settings while AirChat isn't
  exempt, opening the system list.
- **Desktop: one instance.** Opening AirChat again shows the running
  window (also from the tray) instead of starting a second copy.
- **Installers:** Windows MSIX and portable zip, Linux AppImage and
  tarball, macOS DMG (unsigned for now), built by CI.
- **Releases:** pushing a version tag builds every platform and publishes
  a GitHub Release with this changelog's section as its notes, plus
  checksums. Platforms are signed when their keys are configured;
  Android releases always use the project's own key, so updates install
  over each other.
- **What's new:** after an update, AirChat shows that version's notes
  once; *Settings → What's new* shows them any time.

### Fixed
- **Desktop:** after a voice call ended without closing its floating
  window, the next call's window never appeared.
- The floating call window could open off screen in small app windows; it
  now starts at the bottom right and stays on screen when the window
  shrinks.

### Changed
- **App ids** are `com.airchat.app` everywhere (desktop and iOS builds used
  Flutter's `com.example.airchat` placeholder) and the name shows as
  "AirChat". On macOS and Linux the data folder follows the id, so data
  from earlier development builds isn't picked up; no release used it.
- No app-wide singletons left in calls: the floating call window is app
  state drawn above every page, and the old (1.0/1.1) call audio belongs
  to the call media that uses it.
- Android builds are now one APK per processor type (55–74 MB instead of
  166 MB) plus an App Bundle for the Play Store.
- The unused `web/` project is gone, along with its icon and splash
  settings. Web was never supported (browsers can't open the raw sockets
  AirChat needs).

## Unreleased: adaptive UI (M3, in progress)

### Added
- **Material 3 design system**: one colour seed drives every colour,
  with readable contrast checked in tests for light and dark.
- **Match system colours** (Settings): use your wallpaper colour (Android
  12+) or accent colour (Windows, macOS, Linux).
- **One adaptive layout on every platform.** Phones get a bottom bar,
  tablets a navigation rail, and wide windows the chat list and the open
  chat side by side, with contact info as a third pane on large screens.
  Chosen by window width, so a narrow desktop window works like a phone.
- **Nearby** tab listing devices on the network, with the discovery switch
  and connect by address in one place.
- **Search** in chats, nearby devices and calls.
- **Reply, react, edit, forward and delete for everyone.** Long-press a
  message for the actions. Replies quote the original (tap to jump to
  it); edited messages say so; deleted ones leave a placeholder on both
  devices. Changes made while the other device is away are sent when it
  is back.
- **Encrypted voice calls (WebRTC).** Calls between updated devices use
  Opus with echo cancellation and noise suppression, encrypted with
  DTLS-SRTP and bound to the device identity keys; no internet servers.
  Calls with 1.0/1.1 devices still use the old, unencrypted audio.
- **New call screen.** Shows whether the call is encrypted, the connection
  quality, Connecting / Reconnecting, and why there is no audio (for
  example microphone permission off) instead of failing silently. Mute and
  speaker stay in sync between the call screen, the floating window and
  the banner; turning the speaker off prefers a Bluetooth headset.
- **Video calls** between updated devices, encrypted like voice calls.
  Answer with voice only if you'd rather not show your camera; turn the
  camera off and on, or switch cameras, during the call. A video call to a
  1.0/1.1 device becomes a voice call.
- **Calls ring like phone calls** on Android and iOS while AirChat is in
  the background: CallKit on iPhone, a full-screen incoming call (also on
  the lock screen) on Android. Can be turned off in Settings.
- Fixed: hanging up or declining from the in-call banner left the call
  audio running.
- **Typing indicator**: the chat header shows "typing…" while the other
  person writes (updated devices).
- **Identity key in the system keystore** (Keychain, Android Keystore,
  Windows DPAPI, Linux keyring) instead of the settings file; moved
  automatically, without changing the device's identity. The old copy
  is then wiped from the settings file (Hive keeps deleted records on
  disk until the file is compacted).
- **Replay protection**: on connections between updated devices, a
  recorded message can no longer be sent again, or bounced back to its
  sender. Encrypted messages are also about 2.7× smaller on the wire.
- **Welcome flow** on first run (what AirChat is, your name, and
  notifications with an explanation before the system asks), replacing
  the name dialog.
- **"Can't see a device?"** helper under Nearby, with live checks of this
  device, things to check on both, and ways to connect directly.
- Accessibility guideline checks (tap targets, labels, contrast) on the
  main screens; app strings moving to ARB files for translation.
- **Desktop:** closing the window keeps AirChat running in the system
  tray; drag files onto a chat or paste images and copied files to send
  them; keyboard shortcuts (Ctrl+/ lists them).
- **Transfer speed, time left and cancel** on every file transfer, in
  either direction.
- **Voice-note waveforms** you can tap or drag to seek; voice notes no
  longer load a media player until played.
- **Media gallery** per chat: photos and videos, files and voice notes,
  grouped by month.
- **Search in a chat**, with the match highlighted and a jump to the
  message.
- **QR codes**: show your code (Nearby or Settings) and scan another
  device's to connect and verify it in one step, even on networks that
  block discovery. Scanning works on Android, iOS and macOS; Windows and
  Linux show their code for a phone to scan.
- **Contact info**: presence or last seen, security code status, and
  everything shared in the chat.
- **Day separators** in chats, avatars with a presence dot, and an unread
  badge on Chats.
- **Message notifications** switch in Settings, now honoured on every
  platform. Settings also shows this device's addresses.
- On desktop, **Enter** sends and **Shift+Enter** adds a line; **Esc**
  closes the open chat.

### Changed
- **The Poppins font is bundled** instead of downloaded at runtime, so text
  looks right offline. Its licence is on the licences page.
- Message bubbles, ticks and the voice-note player take their colours from
  the theme. In dark mode, sent bubbles no longer blend into the background.
- The chat, the home screen and settings are each one screen instead of
  separate phone and desktop versions, so features no longer differ by
  platform.
- **Delete chat** now offers to delete the chat's media from the device.
- Database schema 2 (upgraded automatically on first start).
- Protocol v2 gains replies and message actions (section 4.7).
- Voice notes start with a tap on every platform (before: tap on Windows,
  long-press elsewhere), with pause, discard and send.
- Clearer wording: "On this network" and "Last seen …" instead of "Not
  Available".

### Removed
- `google_fonts`.
- The **Status** tab ("coming soon") and the **Forward** and **Mute**
  buttons that only said "not implemented".

## Unreleased: core rewrite (M2)

Still compatible with 1.0 and 1.1 devices on the network. Two 1.2 devices
use the new protocol v2.

### Added
- **Messages sent while offline wait and go out automatically.** You can
  write and send at any time; messages are queued and sent in order as soon
  as the other device is back. The app reconnects to it by itself.
- **Delivered and read ticks** (✓ sent, ✓✓ delivered, blue ✓✓ read) between
  1.2 devices.
- **Failed attachments can be retried** with a tap.
- **Identity keys.** Each device now has a long-term key that signs every
  connection. A contact whose key changes is blocked until you accept the
  new key, and you are told about it in the chat.
- **Security code.** Compare a 60-digit code with a contact (chat menu →
  Security code) to make sure nobody is intercepting your chats, then mark
  them verified.
- Connections to a device that disappeared without closing (Wi-Fi off,
  sleep) are detected within 45 seconds.
- **Devices are also found with mDNS (Bonjour).** This works on networks
  that drop broadcasts, and lets iPhones find and be found.
- **Connect by address**: type another device's IP address when it doesn't
  show up by itself. The app shows its own address for the other person.
- Discovery follows network changes (joining or switching Wi-Fi, turning on
  a hotspot) without restarting the app.
- Devices that leave without saying goodbye disappear from the list after
  10 seconds, including ones connected to by address.
- **Large files stream instead of loading into memory**, and an
  interrupted transfer (Wi-Fi drop, app closed, device asleep) pauses and
  **continues where it stopped** when the devices reconnect. Between 1.2
  devices.
- File names and sizes are now encrypted too (between 1.2 devices), and
  every 64 KiB piece of a file is checked as it arrives. A tampered file is
  rejected at once instead of after the whole download.
- Debug builds print the app's network log to the console (`adb logcat`,
  `flutter logs`), for testing on devices.

### Changed
- **Chat history moved to an SQLite database (Drift).** Messages are stored
  as separate rows with indexes, so opening a long chat no longer loads or
  rewrites the whole conversation. Existing history is copied over
  automatically on first start; the old files are kept as a backup.
- **State management moved to Riverpod.** The `provider` package is gone.
- One service (`ChatService`) now stores every message, file, transfer
  update and call. Screens only read from the database.
- Chats load 100 messages at a time and load more as you scroll up.
- New message ids are UUIDv7.
- **Navigation uses go_router.** Every page has a route (`/chat/<id>`,
  `/call/<id>`, `/settings`, ...); see `docs/architecture/navigation.md`.
- The transport is created once at startup and reached through Riverpod;
  the static `ConnectionService` facade, the transport singleton and the
  global navigator key are gone.
- A file transfer now carries its message id, so sender and receiver store
  the file under the same id.

### Fixed
- **Discovery used only the first network interface**, so a VPN or a
  virtual adapter (Docker, Hyper-V, WSL) could hide the Wi-Fi. It now
  announces on every interface.
- A device on two networks or found two ways was listed twice.
- Android builds failed against the current plugins (compile SDK 37 is now
  used) and, on Windows, when the project and the pub cache were on
  different drives.
- **A peer could post messages under another device's id.** The sender id
  is now taken from the connection instead of the message, and a connection
  can't switch to another id after the handshake.
- **Connections between 1.2 devices are authenticated**, so another device
  on the network can no longer silently intercept them after the first
  connection (protocol v1 had no peer authentication). Both sides confirm
  the key before either one sends anything.
- A file's final status could be lost if it arrived before the message was
  saved; incoming events are now stored strictly in order.
- Transfers interrupted by closing the app no longer show "in progress"
  forever: they are paused and resume on the next connection.
- A sent file is only marked done once the other device confirms it saved
  it, not as soon as the data left this device.
- The desktop chat pane leaked a keyboard focus node each time a chat was
  opened.
- Tapping the in-call banner crashed when the caller wasn't a saved contact.
- Deleting a single message on desktop could delete the wrong one.

## 1.1.0: Stable base (M1)

Compatible with 1.0: the same wire protocol and the same on-disk data, so
existing chats are kept and 1.1 can talk to 1.0 devices.

### Fixed
- **Chats with more than one device broke encryption.** All connections
  shared one key, so connecting a second device made the first one's
  messages undecryptable. Each connection now has its own keys.
- **Path traversal in received files.** A peer could send a file name like
  `../../x` and write outside the download folder. Names are now sanitised.
- **File data could be silently lost.** Incoming data was processed by an
  async callback that didn't wait, so chunks arriving while a file header
  was being handled were dropped. Frames are now processed strictly in order.
- **Transfers slowed down and the UI stuttered** because the receive
  buffer was copied for every frame, every chat screen leaked a progress
  listener, and the whole conversation was saved for every 64 KiB chunk.
  Progress is now saved at most twice a second by one app-wide tracker.
- **Transfers stayed "in progress" forever** if the chat was closed before
  they finished.
- Two files sent to the same device at once could corrupt each other; they
  are now queued.
- When two devices connected to each other at the same time, both
  connections could be closed.
- A device was shown as connected before encryption was ready, so early
  messages failed.
- Failed sends now show **Failed** instead of looking sent.
- Voice notes failed on Android 13+ (an unnecessary storage permission
  request was always denied).
- Notifications never appeared on Android 13+ (the runtime permission was
  never requested).
- The app could crash when a call-end message arrived after the call had
  already ended.
- macOS release builds couldn't use the network or microphone (missing
  entitlements).
- iOS was missing the required camera, microphone, photo library and
  local network usage descriptions.
- Windows treated the app as new on every launch for notifications.
- Sent files with the same name overwrote each other.
- Malicious or corrupt peers can no longer make the app buffer gigabytes
  with a fake frame length (16 MiB cap).

### Changed
- Flutter 3.50 and Dart 3.14; Material now comes from the `material_ui`
  package.
- All dependencies upgraded to current major versions.
- `hive` replaced by the maintained, compatible `hive_ce`.
- `lib/` reorganised by layer and feature; see
  `docs/architecture/project-structure.md`.
- Android build moved to Kotlin DSL with AGP 9.3, Kotlin 2.4 and Gradle 9.5;
  namespace is now `com.airchat.app`.
- Minimum iOS 15.0 and macOS 12.0 (Flutter 3.50 minimums).
- Stricter static analysis (`strict-casts`, `strict-inference`, and more).

### Removed
- Leftover Android Nearby Connections code and its dependency.
- Unused permissions: Bluetooth, location, `REQUEST_INSTALL_PACKAGES`,
  `READ_MEDIA_*`, cleartext traffic.
- Unused packages: `video_player`, `media_scanner`, `cupertino_icons`,
  `just_audio_windows` (conflicted with `just_audio_media_kit`),
  `media_kit_libs_windows_audio`, `image_picker_platform_interface`.
- Settings toggles that had no effect on LAN (auto accept, auto connect,
  auto advertise, auto discover).
- The unused splash screen widget and banner controller.

### Added
- Test suite (32 tests): crypto, frame codec, file names, the transport over
  real sockets, and a widget test.
- GitHub Actions CI: generated-code check, format, analyze, tests, and builds
  for Android, iOS, macOS, Windows and Linux.
- Developer documentation in `docs/`.

## 1.0.0: MVP

First LAN version: UDP discovery, encrypted TCP chat and files, voice calls.
