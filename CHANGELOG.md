# Changelog

All notable changes to AirChat. Versions follow `pubspec.yaml`.

## Unreleased

A rewrite of AirChat: new design on every platform, encrypted voice and
video calls, messages that wait for offline devices, resumable transfers,
verified contacts, and installers for every platform.

Still works with 1.0 devices on the network (messages, files and voice
calls). Features marked *updated devices* need this version on both sides.

### Messaging
- **Messages sent while offline wait and go out automatically.** You can
  write and send at any time; messages are queued and sent in order as soon
  as the other device is back. The app reconnects to it by itself.
- **Delivered and read ticks** (✓ sent, ✓✓ delivered, blue ✓✓ read)
  between updated devices.
- **Reply, react, edit, forward and delete for everyone.** Long-press a
  message for the actions, or swipe it to the right to reply. Replies
  quote the original (tap to jump to it); edited messages say so; deleted ones leave a placeholder on both
  devices. Changes made while the other device is away are sent when it
  is back.
- **Text formatting like WhatsApp:** `*bold*`, `_italic_`, `~strike~`,
  `` `code` `` and ```` ``` ```` blocks, `-` lists and `>` quotes. The
  message field shows it as you type; select text to pick Bold, Italic,
  Strikethrough or Monospace (Ctrl+B / Ctrl+I on desktop).
- **Captions on photos and videos.** Add one per item in the send
  preview; it shows under the picture, in the viewer, in the chat list,
  and search finds it. Older (1.x) devices get the photo without it.
- **Crop, rotate, draw and write on photos before sending.** Edit in the
  send preview opens a photo editor: crop (free or to a shape such as
  square or 16:9) and turn the photo; pen, highlighter and text in ten
  colours; text can be moved, resized and turned; undo and redo, which
  carry on when the photo is edited again. The photo on your device stays as it was. Photos and videos picked in the attach sheet now go through the
  send preview too.
- **Emoji everywhere.** An emoji panel in the composer with categories,
  search, recently used and skin tones; it takes the keyboard's place on
  phones. Messages of only one to three emoji are shown large.
- **GIFs and stickers from the keyboard** (Android: Gboard, Samsung
  Keyboard) are sent straight away. GIFs play in chats with a GIF badge;
  stickers show on their own, without a bubble.
- **Media sorted like other messengers**: AirChat Images, Video, Audio,
  Voice Notes, Documents and Stickers folders, each with a hidden Sent
  folder. Received photos and videos show in the phone's Gallery (Android)
  or are saved to an AirChat album in Photos (iPhone); a switch in Settings
  turns this off. On iPhone the AirChat folder is in the Files app.
- **React with any emoji.** Long-press a message for a bar of quick
  reactions (your most used ones) right over it, or **+** for the full
  picker. Tap a reaction under a message to take yours back or to join
  theirs.
- **Select chats in the chat list**: long-press a chat, tap more, and
  the top bar shows Pin, Delete, and Select all, Mark as read and Clear
  chat. **Pinned chats** (up to 3) stay on top with a pin.
- **Typing indicator**: the chat header shows "typing…" while the other
  person writes (updated devices).
- **Search** in chats, nearby devices and calls, and **search in a chat**,
  with the match highlighted, a jump to the message, and a × to clear the
  field.
- **Contact info**: presence or last seen, security code status, and
  everything shared in the chat. Tap the name in the chat header, or use
  the ⋮ menu (which also holds Search).
- **Day separators** in chats, avatars with a presence dot, and an unread
  badge on Chats.
- Long chats open quickly: 100 messages load at a time, and more as you
  scroll up.
- Failed sends show **Failed** instead of looking sent.
- **Delete chat** offers to delete the chat's media from the device.
- **Message notifications** switch in Settings, honoured on every
  platform.
- **Tapping a notification opens the chat**, or the call while it still
  rings. On desktop it also brings AirChat back from the tray, and on
  Windows a click starts AirChat if it isn't running.
- **One notification per chat, like WhatsApp.** New messages from the same
  person add to their chat's notification instead of piling up as separate
  ones; an album reads "📷 4 photos" and sounds once. On Android, chats are
  bundled under "5 messages from 2 chats"; on desktop the chat's
  notification shows how many messages there are and the newest ones.
  Photos, videos, voice messages, stickers and files are named as in the
  chat list.

### Calls
- **Encrypted voice calls (WebRTC).** Calls between updated devices use
  Opus with echo cancellation and noise suppression, encrypted with
  DTLS-SRTP and bound to the device identity keys; no internet servers.
  Calls with 1.0 devices still use the old, unencrypted audio.
- **Video calls** between updated devices, encrypted like voice calls.
  Answer with voice only if you'd rather not show your camera; turn the
  camera off and on, or switch cameras, during the call. A video call to a
  1.0 device becomes a voice call.
- **New call screen.** Shows whether the call is encrypted, the connection
  quality, Connecting / Reconnecting, and why there is no audio (for
  example microphone permission off) instead of failing silently. Mute and
  speaker stay in sync between the call screen, the floating window and
  the banner; turning the speaker off prefers a Bluetooth headset.
- **Calls ring like phone calls** on Android and iOS while AirChat is in
  the background: CallKit on iPhone, a full-screen incoming call (also on
  the lock screen) on Android. Can be turned off in Settings.
- The floating call window starts at the bottom right and stays on screen
  when the app window shrinks.
- **Video calls like WhatsApp.** Tap your camera tile to swap it with the
  other side, drag it to any corner, tap the picture to hide the buttons
  (they also hide by themselves), and double-tap to see the whole picture.
  On Android, leaving the app during a video call keeps it in a
  picture-in-picture window. The buttons are small icons in one bar at the
  bottom, and your camera tile always stays above them.
- **Calls survive network drops.** A call that loses its connection shows
  Reconnecting… and comes back by itself when both devices are on the
  network again, even after a Wi-Fi change, without redialling. If it
  isn't back within 60 seconds it ends on both sides with *Call ended:
  connection lost*. Hanging up while the other device is unreachable turns
  your microphone and camera off at once, and the other device is told as
  soon as it reconnects. An unanswered incoming call stops ringing after
  60 seconds, or when the caller's device drops off, and is logged as
  missed.
- **Call log knows voice from video.** The Calls tab, the chat list and the
  chat show *Video call* or *Voice call*, and calling back uses the same
  type. Calls in a chat are tappable entries, like WhatsApp: tap one to
  call back.

### Files and media
- **Large files stream instead of loading into memory**, and an
  interrupted transfer (Wi-Fi drop, app closed, device asleep) pauses and
  **continues where it stopped** when the devices reconnect (updated
  devices).
- **Transfer speed, time left and cancel** on every file transfer, in
  either direction.
- **Much faster file transfers on phones.** File encryption now uses the
  phone's or computer's built-in AES hardware instead of slower app code,
  so transfers are limited by Wi-Fi rather than the CPU. Works with
  devices that don't have this version yet.
- **Failed attachments can be retried** with a tap.
- **Send several at once.** A new attach sheet with tabs for Gallery,
  Files, Audio, Recent and Clipboard. Pick things in any tab (numbers show
  the send order) and send them with a caption from the sheet; it shows the
  total size, always at original quality. Recent lists files already sent or
  received in any chat, and Clipboard sends what you copied. On phones the
  Gallery tab shows your own photos and videos (with access to only some
  photos respected). Every picker takes several.
- **A camera in the app**: tap the shutter for a photo, hold it to record
  a video. The attach sheet's Camera and the camera button in the message
  field both open it. Photos and videos show full screen before sending,
  where you can remove some or add more; the camera can record videos too.
- **Albums**: photos and videos sent together show as one bubble in the
  chat, however many: a grid of up to four, with "+N" on the last tile
  for the rest. Tapping "+N" lists them all at full width. Each one is
  still tappable, selectable and has its own progress; "Sending 2 of 5"
  under the album while they go out.
- **A tidier message field**: the text, its emoji, attach and camera
  buttons and the send/record button are all one height, with matching
  icons and text size, on phones and desktop.
- **Media gallery** per chat: photos and videos, files and voice notes,
  grouped by month.
- **A new photo and video viewer.** Photos grow out of their bubble and
  open at once; swipe through photos and videos together; drag down to
  close; animated double-tap zoom; a bar with who sent it, when, and
  "3 of 12". Videos play at once with a seek bar and mute, double-tap a
  side to skip 10 s, hold for 2x, a full-screen button, and stop when
  you swipe on.
- **Video thumbnails** are made once and show the video's length; chats
  with many videos scroll smoothly.
- **Voice notes** start with a tap on every platform and record right in
  the message bar, with pause, discard and send (Esc and Enter on
  desktop); waveforms you can tap or drag to seek. One note plays at a
  time, and it keeps playing while you scroll the chat.
- A sent file is only marked done once the other device confirms it saved
  it.

### Finding devices
- **Nearby** tab listing devices on the network, with the discovery switch
  and connect by address in one place.
- **Devices are also found with mDNS (Bonjour).** This works on networks
  that drop broadcasts, and lets iPhones find and be found.
- **Connect by address**: type another device's IP address when it doesn't
  show up by itself. The app shows its own addresses (also in Settings).
- **QR codes**: show your code (Nearby or Settings) and scan another
  device's to connect and verify it in one step, even on networks that
  block discovery. Scanning works on Android, iOS and macOS; Windows and
  Linux show their code for a phone to scan.
- **"Can't see a device?"** helper under Nearby, with live checks of this
  device, things to check on both, and ways to connect directly.
- **Devices you've talked to reconnect by themselves**, without waiting
  for you to send something: when they show up, after a Wi-Fi change or
  drop, and on another subnet of a large network where discovery can't
  see them, and also with discovery switched off. AirChat remembers the
  addresses it reached each device at, also across restarts. When both devices moved, one you're connected to
  can tell each where the other is now. Contact info says when a device
  is behind a router and has to connect to you.
- **Scan network range** (Settings → Connection, "Can't see a device?"):
  find AirChat devices on other parts of a large network by asking a
  range of addresses, such as `10.20.0.0/22`. AirChat also looks for a
  contact it can't reach around the address it was last seen at (can be
  turned off).
- **See why a device doesn't connect.** Contact info shows whether
  AirChat reconnects to it by itself (switch it off per contact), the
  addresses it was reached at with **Try now**, and what happened lately.
  Settings → Connection has a **connection log** of connections, failed
  attempts and network changes, to copy into a problem report.
- **AirChat checks that other devices can reach it.** If it stops
  answering connections it restarts its server by itself; Settings →
  Connection and "Can't see a device?" say when this device can't be
  reached and what to do.
- Discovery uses every network interface (a VPN or virtual adapter no
  longer hides the Wi-Fi) and follows network changes without restarting
  the app, including moving to another subnet on the same Wi-Fi.
- Devices that leave without saying goodbye disappear from the list after
  10 seconds; a connection to a device that vanished (Wi-Fi off, sleep) is
  detected within 45 seconds. A device found two ways is listed once.
- Clearer wording: "On this network" and "Last seen …" instead of "Not
  Available".

### Security and privacy
- **Identity keys.** Each device has a long-term key that signs every
  connection, kept in the system keystore (Keychain, Android Keystore,
  Windows DPAPI, Linux keyring). A contact whose key changes is blocked
  until you accept the new key, and you are told about it in the chat.
- **Security code.** Compare a 60-digit code with a contact (chat menu →
  Security code) to make sure nobody is intercepting your chats, then mark
  them verified.
- **Authenticated connections** between updated devices: another device
  on the network can no longer silently intercept them.
- **Replay protection**: a recorded message can no longer be sent again,
  or bounced back to its sender (updated devices). Encrypted messages are
  also about 2.7× smaller on the wire.
- File names and sizes are encrypted too, and every 64 KiB piece of a file
  is checked as it arrives, so a tampered file is rejected at once
  (updated devices).
- A peer can no longer post messages under another device's id, or write
  outside the download folder with a file name like `../../x`.
- Corrupt or malicious peers can no longer make the app buffer gigabytes
  with a fake frame length (16 MiB cap).

### Design
- **New logo, icons and launch screens** on every platform, drawn from
  one source in the brand blue: an Android adaptive icon with a themed
  (monochrome) version, a white status-bar notification icon, a sharp
  Windows icon at every size, a macOS-shaped icon, and a blue launch
  screen that looks the same in dark mode. The logo also shows on the
  welcome screen and in About. The app's own colours now come from the
  same blue, so buttons, sent bubbles and the incoming-call screen match
  the icon.
- **Redesigned chat bubbles.** The time and ticks sit inside the bubble,
  at the end of the last line, instead of on a line of their own under
  every message, so a chat shows far more at once. On photos they sit on
  the picture. Messages sent in a row are grouped: closer together, with
  a tail only on the last one. In dark mode, sent bubbles are a deeper
  blue.
- **Chat backgrounds** (Settings → Appearance): a subtle doodle pattern
  in the app's colour (the new default), plain, five soft colours, or a
  photo of your own, darkened in dark mode. Previews show how each looks
  with bubbles on it.
- **Colourful avatars**: each contact gets one of eight soft colours,
  the same on every screen, call screens included.
- **Friendlier empty screens**: an icon in a soft circle that fades in,
  red for errors, the logo on the desktop's "pick a chat" pane, and the
  same look in the chat's media gallery tabs.
- **Smoother chats**: new messages slide in at the bottom instead of
  appearing all at once, ticks pop as they turn to ✓✓ and blue, and
  "typing" shows animated dots. Windows and Linux get the same page
  transition as Android. All of it is switched off when the system asks
  for reduced motion.
- **Times on the 12-hour clock** (`2:05 PM`) everywhere, always in the
  time zone the device is in. Lengths of time read naturally: call lengths
  as "1 min 5 sec", time left on a transfer as "3 min left", and running
  times like a clock (`1:02:05` past an hour, for calls, voice notes and
  videos).
- **One adaptive layout on every platform.** Phones get a bottom bar,
  tablets a navigation rail, and wide windows the chat list and the open
  chat side by side, with contact info as a third pane on large screens.
  Chosen by window width, so a narrow desktop window works like a phone.
- **Material 3**: one colour seed drives every colour, with readable
  contrast in light and dark. In dark mode, sent bubbles no longer blend
  into the background.
- **Match system colours** (Settings): use your wallpaper colour (Android
  12+) or accent colour (Windows, macOS, Linux).
- **Organised Settings**, like other messengers: your profile card on
  top (name, avatar, QR code), then Appearance, Notifications and calls,
  Storage and media, Connection and Help, each on its own page. Wide
  windows show the list and the open section side by side.
- **Welcome flow** on first run (what AirChat is, your name, and
  notifications with an explanation before the system asks).
- **The Poppins font is bundled**, so text looks right offline.
- Accessibility checks (tap targets, labels, contrast) on the main
  screens; app strings are ready for translation.

### Sharing
- **Share → AirChat** from any app on Android and Windows (MSIX): photos,
  videos, files, links and text. Choose one or more chats on **Send to…**,
  edit the message, add captions to photos and videos, send.

### Desktop
- Closing the window keeps AirChat running in the **system tray**.
- **One instance**: opening AirChat again shows the running window.
- **Drag files** onto a chat, or **paste** images and copied files, to
  send them.
- **Keyboard shortcuts** (Ctrl+/ lists them). **Enter** sends and
  **Shift+Enter** adds a line; **Esc** closes the open chat.
- **Panels instead of phone sheets.** The attach sheet opens just above
  the attach button and the full reaction picker beside the message, as
  panels that close with Esc or a click outside; *My QR code* is a dialog.

### Android
- **Back on the home screen** sends AirChat to the background like the
  Home button, so it stays reachable (no more "Exit App?" dialog). Swipe it
  away from recent apps to quit.
- **Stays reachable in the background.** A foreground service with an
  ongoing notification ("Connected to 2 devices") keeps AirChat running so
  messages and calls arrive while it's in the background. It stops when
  the app is swiped away. On by default; *Settings → Connection → Stay
  reachable in the background* turns it off.
- **Battery optimisation hint** in Settings while AirChat isn't exempt,
  opening the system list.
- Smaller downloads: one APK per processor type (55–74 MB instead of
  166 MB), plus an App Bundle for the Play Store.
- Voice notes and notifications work on Android 13+.

### Install and updates
- **Installers:** Windows MSIX and portable zip, Linux AppImage and
  tarball, macOS DMG (unsigned for now), Android APKs.
- **Releases** are built by CI for every platform and published with
  checksums. Android releases are always signed with the project's own
  key, so updates install over each other.
- **What's new:** after an update, AirChat shows that version's notes
  once; *Settings → What's new* shows them any time.
- **App ids** are `com.airchat.app` everywhere and the name shows as
  "AirChat".

### Fixed
- **Chats with more than one device broke encryption**: connecting a
  second device made the first one's messages undecryptable.
- **File data could be silently lost** while a file header was being
  handled; two files sent at once could corrupt each other; sent files
  with the same name overwrote each other.
- **Transfers slowed down and the UI stuttered** during large transfers,
  and transfers could stay "in progress" forever.
- When two devices connected to each other at the same time, both
  connections could be closed; a device showed as connected before
  encryption was ready, so early messages failed.
- The app could crash when a call-end message arrived after the call had
  ended, or when tapping the in-call banner for a caller who wasn't a
  saved contact.
- Hanging up or declining from the in-call banner left the call audio
  running.
- On desktop, deleting a single message could delete the wrong one.
- macOS release builds couldn't use the network or microphone; iOS was
  missing its camera, microphone, photo library and local network
  descriptions; Windows treated the app as new on every launch for
  notifications.
- On Linux, notifications and the app window (taskbar, Alt-Tab) had no
  AirChat icon.
- On Windows, notifications had no AirChat icon, clicking one did nothing,
  and AirChat could close by itself when its window came back to the
  front (often during calls).

### Under the hood
- Flutter 3.50 and Dart 3.14; all dependencies on current major versions.
- **Chat history moved to an SQLite database (Drift)**, copied over
  automatically on first start; the old files are kept as a backup.
- Riverpod for state, go_router for navigation, and one `ChatService`
  that stores every message, file, transfer and call.
- Protocol v2 between updated devices; 1.0 devices keep protocol v1.
- Minimum iOS 15.0 and macOS 12.0; Android build on Kotlin DSL, AGP 9.3,
  Kotlin 2.4 and Gradle 9.5.
- Automated tests, CI builds for every platform, and documentation in
  `docs/`.

### Removed
- The **Status** tab ("coming soon") and the **Forward** and **Mute**
  buttons that only said "not implemented".
- Settings toggles that had no effect on a local network (auto accept,
  auto connect, auto advertise, auto discover).
- Unused permissions: Bluetooth, location, `REQUEST_INSTALL_PACKAGES`,
  `READ_MEDIA_*`, cleartext traffic.
- Unused code and packages, including the Android Nearby Connections code,
  `google_fonts`, `provider` and `hive` (replaced by `hive_ce`).
- The unused web project. Web was never supported: browsers can't open
  the raw sockets AirChat needs.

## 1.0.0: MVP

First LAN version: UDP discovery, encrypted TCP chat and files, voice calls.
