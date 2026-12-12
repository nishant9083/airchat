# Changelog

All notable changes to AirChat. Versions follow `pubspec.yaml`.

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
