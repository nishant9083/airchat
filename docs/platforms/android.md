# Android

| | |
|---|---|
| Application id / namespace | `com.airchat.app` |
| Min SDK | 24 (Flutter default) |
| Target / compile SDK | Flutter defaults (36 with Flutter 3.50) |
| Build | Gradle 9.5 with Kotlin DSL, AGP 9.3.1, Kotlin 2.4.20 |
| Native code | `MainActivity.kt` only; all networking is in Dart |

The application id must never change: it identifies the app to the Play Store
and to existing installs.

## Permissions

`android/app/src/main/AndroidManifest.xml`

| Permission | Why |
|---|---|
| `INTERNET` | Sockets for discovery, messages and calls. Required even on a LAN |
| `ACCESS_WIFI_STATE`, `ACCESS_NETWORK_STATE` | Reading network state |
| `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS` | Voice notes and calls |
| `POST_NOTIFICATIONS` | Message and call notifications (asked at runtime on Android 13+) |
| `USE_FULL_SCREEN_INTENT` | Incoming-call screen over the lock screen |
| `READ_EXTERNAL_STORAGE` (≤ API 32) | Picking files on Android 12 and older |

Removed in 1.1, left over from the Nearby version or unused: Bluetooth
permissions, location, `CHANGE_WIFI_STATE`, the `READ_MEDIA_*` permissions
(the system pickers don't need them), and `REQUEST_INSTALL_PACKAGES`
(Google Play rejects apps that declare it without a reason).
`usesCleartextTraffic` and `network_security_config.xml` were also removed;
they only affect HTTP clients, not raw sockets.

## Storage

Files go to the app's media folder
`/storage/emulated/0/Android/media/com.airchat.app/AirChat`, which needs no
storage permission. See [storage](../data/storage.md#file-locations).

## Release builds

- R8 minification and resource shrinking are on. Rules are in
  `android/app/proguard-rules.pro`.
- Signing uses `android/key.properties` if it exists; otherwise the debug key,
  so CI and local release builds work.

## Known issues / planned

- Discovery may miss broadcasts on some devices without a
  `WifiManager.MulticastLock` (M2, with mDNS).
- No foreground service yet, so the app stops receiving once Android
  suspends it in the background (M5).
