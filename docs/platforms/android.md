# Android

| | |
|---|---|
| Application id / namespace | `com.airchat.app` |
| Min SDK | 24 (Flutter default) |
| Target SDK | Flutter default (36 with Flutter 3.50) |
| Compile SDK | 37: `flutter_local_notifications`, `permission_handler` and `androidx.core` 1.19 require it. Doesn't change runtime behaviour |
| Build | Gradle 9.5 with Kotlin DSL, AGP 9.3.1, Kotlin 2.4.20 |
| Native code | `MainActivity.kt` only; all networking is in Dart |

The application id must never change: it identifies the app to the Play Store
and to existing installs.

## Permissions

`android/app/src/main/AndroidManifest.xml`

| Permission | Why |
|---|---|
| `INTERNET` | Sockets for discovery, messages and calls. Required even on a LAN |
| `CHANGE_WIFI_MULTICAST_STATE` | Added by the `bonsoir` plugin: the Wi-Fi multicast lock for mDNS (and broadcasts) |
| `ACCESS_WIFI_STATE`, `ACCESS_NETWORK_STATE` | Reading network state |
| `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS` | Voice notes and calls |
| `POST_NOTIFICATIONS` | Message and call notifications (asked in the [welcome flow](../features/onboarding.md) on Android 13+) |
| `USE_FULL_SCREEN_INTENT` | The [system call screen](../features/calls.md#system-call-screen) over the lock screen. Android 14+ asks the user to allow it in settings (done when the setting is turned on) |
| `READ_EXTERNAL_STORAGE` (≤ API 32) | Picking files on Android 12 and older |
| `CAMERA` | Video calls and scanning [QR codes](../features/qr.md), asked the first time either is used. Declared by the app (and by `mobile_scanner`), with the camera feature optional so devices without one can install. The camera for photos goes through the system camera app and needs no permission |

Removed in 1.1, left over from the Nearby version or unused: Bluetooth
permissions, location, `CHANGE_WIFI_STATE`, the `READ_MEDIA_*` permissions
(the system pickers don't need them), and `REQUEST_INSTALL_PACKAGES`
(Google Play rejects apps that declare it without a reason).
`usesCleartextTraffic` and `network_security_config.xml` were also removed;
they only affect HTTP clients, not raw sockets.

## Storage

Files go to the app's media folder
`/storage/emulated/0/Android/media/com.airchat.app/AirChat`, which needs no
storage permission. See [storage](../data/storage.md#files).

## Building on Windows

`android/gradle.properties` sets `kotlin.incremental=false`. With the
project on one drive (`D:`) and the pub cache on another (`C:`), Kotlin's
incremental caches fail with "Could not close incremental caches". CI
builds from scratch, so it loses nothing.

## Release builds

- R8 minification and resource shrinking are on. Rules are in
  `android/app/proguard-rules.pro` (including one for
  `flutter_callkit_incoming`, which reads its parameters by field name).
- Signing uses `android/key.properties` if it exists; otherwise the debug key,
  so CI and local release builds work.

## Known issues / planned

- `MainActivity` stays `singleTop`. The call screen plugin suggests
  `singleInstance`, which can break returning from the file and photo
  pickers; `singleTop` still brings the existing activity forward when a
  call is answered from the lock screen. Check on devices.

- No foreground service yet, so the app stops receiving once Android
  suspends it in the background (M5).
