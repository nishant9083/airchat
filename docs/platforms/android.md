# Android

| | |
|---|---|
| Application id / namespace | `com.airchat.app` |
| Min SDK | 24 (Flutter default) |
| Target SDK | Flutter default (36 with Flutter 3.50) |
| Compile SDK | 37: `flutter_local_notifications`, `permission_handler` and `androidx.core` 1.19 require it. Doesn't change runtime behaviour |
| Build | Gradle 9.5 with Kotlin DSL, AGP 9.3.1, Kotlin 2.4.20 |
| Native code | `MainActivity.kt` only: one channel, `airchat/video_thumbnail`, makes video stills with `MediaMetadataRetriever`; all networking is in Dart |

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
| `READ_EXTERNAL_STORAGE` (≤ API 32) | Picking files, and the attach sheet's gallery, on Android 12 and older |
| `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO` | The attach sheet's Gallery showing the phone's photos and videos (Android 13+), asked the first time the sheet opens |
| `READ_MEDIA_VISUAL_USER_SELECTED` | Lets Android 14+ offer "Allow limited access" (some photos only) instead of all or nothing |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_REMOTE_MESSAGING` | [Staying reachable](#staying-reachable-in-the-background) in the background |
| `WAKE_LOCK` | Added by `flutter_foreground_task`: the wake and Wi-Fi locks the service holds |
| `CAMERA` | Video calls, the [chat camera](../features/chat.md#attachments) and scanning [QR codes](../features/qr.md), asked the first time each is used. Declared by the app (and by `mobile_scanner`), with the camera feature optional so devices without one can install |

`RECEIVE_BOOT_COMPLETED`, which `flutter_foreground_task` adds, is removed
in the manifest (with the plugin's boot receiver): the service never starts
at boot, because the network code needs the app's UI engine.

Removed in 1.1, left over from the Nearby version or unused: Bluetooth
permissions, location, `CHANGE_WIFI_STATE`, the `READ_MEDIA_*` permissions
(the system pickers don't need them), and `REQUEST_INSTALL_PACKAGES`
(Google Play rejects apps that declare it without a reason).
`usesCleartextTraffic` and `network_security_config.xml` were also removed;
they only affect HTTP clients, not raw sockets.

## Staying reachable in the background

Android suspends apps in the background, and then other devices can't
connect, send messages or call. While the *Stay reachable in the
background* setting is on (the default), AirChat runs a **foreground
service** with an ongoing notification:

- Type `remoteMessaging` (Android 14+ requires a type; this one is for
  passing messages between the user's devices and needs no extra
  permission).
- Holds a **Wi-Fi lock** and a partial **wake lock**: LAN sockets go quiet
  when Wi-Fi sleeps. This costs some battery, which is why it's a setting.
- The notification says how many devices are connected
  ("Ready for messages and calls on this network", "Connected to 2 devices").
  Its channel, *Staying reachable*, is silent and low importance, so users
  can hide it in the system settings without stopping the service.
- **Back doesn't close it.** Back on the home screen moves AirChat to the
  background like the Home button (`airchat/app` channel, `moveToBack`),
  so it stays reachable.
- **Stops when the app is swiped away** (`android:stopWithTask` on the
  service). The network code runs in the app's main isolate, which ends
  with the task, so a service left running would promise reachability it
  can't deliver. Set in the manifest on purpose: the plugin's Dart
  `stopWithTask` option instead stops the service as soon as no activity
  is resumed, i.e. every time the app goes to the background.

Code: `lib/app/android/keep_alive.dart` (`KeepAlive`, `KeepAliveController`,
`AndroidKeepAlive`) and `keep_alive_host.dart`, which runs the controller
for the app's lifetime. The controller serialises changes and applies only
the latest state, so quick toggles never start the service twice.

**Battery optimisation.** Some phones still pause apps that run a
foreground service. Settings shows *Battery optimisation is on* while
AirChat isn't exempt; tapping it opens the system list (no permission
needed, unlike asking directly, which Google Play restricts). Xiaomi/MIUI,
Huawei, Samsung and others also have their own "autostart" or "sleeping
apps" lists; see the [troubleshooter](../features/home.md).

Checked on a Redmi Note 8 Pro (MIUI, Android 11): the service runs, and
with the app sent to the home screen for 2 minutes another device on the
network could still open a connection to it. Not yet checked: hours in the
background with the screen off (Doze), and Android 14+.

## Storage

Files go to the app's media folder
`/storage/emulated/0/Android/media/com.airchat.app/AirChat`, which needs no
storage permission, sorted into `Media/AirChat Images`, `AirChat Video` and
so on. Received photos and videos show in Gallery under those album names:
`MainActivity` has an `airchat/media` channel that hands new files to
`MediaScannerConnection`, and hidden folders (sent copies, stickers, voice
notes, or everything when the setting is off) carry `.nomedia`. See
[media folders](../data/storage.md#media-folders).

## Building on Windows

`android/gradle.properties` sets `kotlin.incremental=false`. With the
project on one drive (`D:`) and the pub cache on another (`C:`), Kotlin's
incremental caches fail with "Could not close incremental caches". CI
builds from scratch, so it loses nothing.

## Plugins that expect built-in Kotlin

The app keeps `android.builtInKotlin=false` (Flutter 3.50's template).
`emoji_picker_flutter` 5 expects AGP's built-in Kotlin and, in this setup,
doesn't add the Kotlin plugin itself, so its Kotlin code was never
compiled and the build failed with "cannot find symbol
EmojiPickerFlutterPlugin". `android/build.gradle.kts` applies the Kotlin
plugin to that one project. Drop the block once the app moves to built-in
Kotlin.

## Release builds

- R8 minification and resource shrinking are on. Rules are in
  `android/app/proguard-rules.pro` (including one for
  `flutter_callkit_incoming`, which reads its parameters by field name).
- Signing uses `android/key.properties` if it exists; otherwise the debug key,
  so CI and local release builds work.
- CI builds one APK per processor type (`flutter build apk --split-per-abi`:
  about 55 MB for `armeabi-v7a`, 64 MB for `arm64-v8a`, 74 MB for
  `x86_64`, against 166 MB for one universal APK; most of it is WebRTC) and
  the App Bundle (`flutter build appbundle`) for the Play Store, which
  splits per device itself. Almost every phone wants `arm64-v8a`.

## Picture-in-picture

`MainActivity` has `android:supportsPictureInPicture="true"`. While the
video call screen is open, Dart allows picture-in-picture over the
`airchat/pip` channel (`setAllowed`). Android 12+ then enters it by itself
when the user leaves the app (`setAutoEnterEnabled`); Android 8–11 enter it
from `onUserLeaveHint`. `enter` does it on demand (the call screen's
button). `onPictureInPictureModeChanged` tells Dart (`changed`), and the
call screen then shows only the big picture. The window is 9:16, like a
phone camera. See [calls](../features/calls.md#video-calls).

## Icons and launch screen

Adaptive launcher icon (`mipmap-anydpi-v26/ic_launcher.xml`): brand blue
background, white bubble foreground, and a monochrome layer for themed
icons on Android 13+. Notifications (messages, calls, the "staying
reachable" one) use `ic_stat_airchat`, a white silhouette Android tints
blue; the foreground service finds it through the
`com.airchat.app.NOTIFICATION_ICON` meta-data. The launch screen is the
white mark on blue, the same in dark mode. All generated; see
[branding](../architecture/branding.md).

## Share target

`ShareReceiverActivity` puts AirChat in the share sheet of other apps
(`ACTION_SEND` / `ACTION_SEND_MULTIPLE`, any type). It's exported,
translucent and kept out of recents; it copies what was shared into
`cache/shared/<uuid>/`, queues it and brings AirChat forward. Dart collects
it over the `airchat/share` channel. See
[sharing](../features/share.md#android).

## Known issues / planned

- `MainActivity` stays `singleTop`. The call screen plugin suggests
  `singleInstance`, which can break returning from the file and photo
  pickers; `singleTop` still brings the existing activity forward when a
  call is answered from the lock screen. Check on devices.

