# Settings

One settings page on every platform (`/settings`), at most 640 wide so it
reads well on desktop.

## Files

| File | Role |
|---|---|
| `features/settings/settings_screen.dart` | The page: profile, appearance, notifications, network, about |
| `features/settings/widgets/theme_mode_picker.dart` | Light/Dark/System picker and the *Match system colours* switch |
| `features/whats_new/release_notes.dart`, `whats_new.dart` | Parses a version's CHANGELOG section (also used by `tool/release_notes.dart` for GitHub Releases); the "what's new" dialog and tile |
| `features/settings/widgets/battery_optimization_tile.dart` | Android: suggests exempting AirChat from battery optimisation |

## Options

| Section | Option | Stored as | Effect |
|---|---|---|---|
| Profile | Your name | `displayName` | Saved with the check button or Enter. If discovery is running it restarts, so other devices see the new name right away |
| Appearance | Theme | `themeMode` | Applied immediately through `themeModeProvider` |
| Appearance | Match system colours | `useSystemColors` | Builds the colours from the platform accent instead of the brand blue. Shown only where the platform has an accent (Android 12+, Windows, macOS, Linux). See [design system](../architecture/design-system.md) |
| Media | Show media in the gallery (Android) / Save media to Photos (iPhone) | `showMediaInGallery` (default on) | Phones only. Received photos and videos appear in Gallery as *AirChat Images* and *AirChat Video*, or are saved to the *AirChat* album in Photos. Turning it off hides media from then on; what the gallery or Photos already shows stays. Turning it back on on Android shows every received photo and video again (they're rescanned); on iPhone it only saves new ones. See [media folders](../data/storage.md#media-folders) |
| Media | Media folder | — | Where AirChat keeps files (`…/Media`). Tapping opens it on desktop; on iPhone it's in the Files app |
| Notifications | Message notifications | `messageNotifications` (default on) | When off, no notification is shown for new messages. Incoming call alerts are not affected. Turning it on asks for the system permission where needed |
| Notifications | Use the phone's call screen | `systemCallScreen` (default on) | Android and iOS only. Incoming calls ring with the [system call screen](calls.md#system-call-screen) while AirChat is in the background. Turning it on asks Android 14+ for the full-screen permission |
| Notifications | Stay reachable in the background | `stayReachable` (default on) | Android only. Runs a [foreground service](../platforms/android.md#staying-reachable-in-the-background) with an ongoing notification so messages and calls arrive in the background |
| Notifications | Battery optimisation is on | — | Android only, shown while AirChat isn't exempt from battery optimisation. Opens the system list to exempt it; re-checked on return |
| Notifications | Keep running in the tray | `closeToTray` (default on) | Desktop only. Closing the window hides AirChat to the [tray](../platforms/desktop.md#system-tray); off, closing quits |
| Notifications | Keyboard shortcuts | — | Desktop only. Lists the [shortcuts](../platforms/desktop.md#keyboard-shortcuts) |
| Network | This device | — | This device's addresses and TCP port, for connecting by address from another device |
| Network | My QR code | — | Shows this device's [QR code](qr.md) for another device to scan |
| Network | Connect by address | — | Opens the [connect by address](home.md#connect-by-address) dialog |
| About | What's new | `lastSeenVersion` | This version's section of `CHANGELOG.md` (bundled as an asset). Also shown once, automatically, on the first start after an update; a fresh install records its version and shows nothing |
| About | About AirChat and licences | — | App name and the licences page, including the bundled Poppins font |

Message notifications are only ever shown while AirChat is in the
background (see [chat](chat.md#notifications)).

## Removed

- **1.1:** the "Auto accept / auto connect / auto advertise / auto discover"
  toggles, left over from the Android Nearby version. They did nothing on
  LAN; their stored values are ignored.
- **M3:** the separate desktop settings page. Its notifications switch
  saved a `notifications` value that was never used; it is ignored, and the
  new switch starts on.

## Tests

`test/features/whats_new/`: finding a version's section (no prefix
matches, Windows line endings), turning it into headings, bullets and
paragraphs, showing it once per update (also from 1.x), nothing for a
version without notes or when the version can't be read, and that the
repository's CHANGELOG has notes for the pubspec version or an
Unreleased section on top.

`test/features/settings/theme_mode_picker_test.dart` checks that choosing a
mode updates the provider, saves it, and that values stored by v1.0 still
load. `battery_optimization_tile_test.dart` checks the tile hides when
AirChat is exempt or the check fails, opens the settings, and hides after
returning exempt.
