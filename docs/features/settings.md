# Settings

Organised like other messengers' settings. The main page (`/settings`) has
a **profile card** on top (avatar, name, and a QR button for *My QR code*),
then the sections in two groups:

| Section | Route | What's in it |
|---|---|---|
| Profile | `/settings/profile` | Your name, *My QR code* (opened by tapping the profile card) |
| Appearance | `/settings/appearance` | Theme, *Match system colours*, chat background |
| Notifications and calls | `/settings/notifications` | Message notifications; the phone's call screen (Android, iOS) |
| Storage and media | `/settings/media` | Gallery / Photos switch (phones), media folder |
| Connection | `/settings/connection` | This device's addresses, whether it can receive connections, the connection log, connect by address; *In the background*: stay reachable and battery optimisation (Android), keep running in the tray (desktop) |
| Help | `/settings/help` | *Can't see a device?* (the [troubleshooter](home.md)), keyboard shortcuts (desktop), what's new, about and licences |

On a phone or narrow window each section opens as its own page. On a wide
window (two-pane size, 840 dp and up) the list stays on the left and the
chosen section shows on the right; choosing another section swaps the
right side without opening a page. Pages are at most 640 wide.

Options that only apply to some platforms are hidden elsewhere, and a
heading whose options are all hidden is left out.

## Files

| File | Role |
|---|---|
| `features/settings/settings_screen.dart` | `SettingsSection` (title, subtitle, icon per section), the profile card, the grouped section list, and the one- or two-pane layout |
| `features/settings/settings_sections.dart` | `SettingsSectionBody`: each section's options. `_SettingSwitch` is a switch bound to one settings key |
| `features/settings/widgets/theme_mode_picker.dart` | Light/Dark/System picker and the *Match system colours* switch |
| `features/whats_new/release_notes.dart`, `whats_new.dart` | Parses a version's CHANGELOG section (also used by `tool/release_notes.dart` for GitHub Releases); the "what's new" dialog and tile |
| `features/settings/widgets/battery_optimization_tile.dart` | Android: suggests exempting AirChat from battery optimisation |

## Options

| Section | Option | Stored as | Effect |
|---|---|---|---|
| Profile | Your name | `displayName` | Saved with the check button or Enter; the profile card updates. If discovery is running it restarts, so other devices see the new name right away |
| Profile | My QR code | — | Shows this device's [QR code](qr.md) for another device to scan. Also the QR button on the profile card |
| Appearance | Theme | `themeMode` | Applied immediately through `themeModeProvider` |
| Appearance | Match system colours | `useSystemColors` | Builds the colours from the platform accent instead of the brand blue. Shown only where the platform has an accent (Android 12+, Windows, macOS, Linux). See [design system](../architecture/design-system.md) |
| Appearance | Chat background | `chatWallpaper` (default `doodles`), `chatWallpaperPhoto` | A row of previews, each a tiny chat on that background: Doodles, Plain, Blue, Green, Sand, Rose, Violet, and Photo. Photo opens the photo picker (a file dialog on desktop); the picked photo is copied into the app, and picking another replaces it. Once a photo was picked, tapping Photo uses it again and a second tap changes it. Applies to every chat at once. See [design system](../architecture/design-system.md#chat-background) |
| Notifications and calls | Message notifications | `messageNotifications` (default on) | When off, no notification is shown for new messages. Incoming call alerts are not affected. Turning it on asks for the system permission where needed |
| Notifications and calls | Use the phone's call screen | `systemCallScreen` (default on) | Android and iOS only. Incoming calls ring with the [system call screen](calls.md#system-call-screen) while AirChat is in the background. Turning it on asks Android 14+ for the full-screen permission |
| Storage and media | Show media in the gallery (Android) / Save media to Photos (iPhone) | `showMediaInGallery` (default on) | Phones only. Received photos and videos appear in Gallery as *AirChat Images* and *AirChat Video*, or are saved to the *AirChat* album in Photos. Turning it off hides media from then on; what the gallery or Photos already shows stays. Turning it back on on Android shows every received photo and video again (they're rescanned); on iPhone it only saves new ones. See [media folders](../data/storage.md#media-folders) |
| Storage and media | Media folder | — | Where AirChat keeps files (`…/Media`). Tapping opens it on desktop; on iPhone it's in the Files app |
| Connection | Addresses | — | This device's addresses and TCP port, for connecting by address from another device |
| Connection | Receiving connections | — | Whether other devices can connect to this one (`ServerStatus`): yes, port couldn't be opened, or not answering even after a restart. **Check** runs the [self-check](../transport/overview.md#server-self-check) now |
| Connection | Connection log | — | Opens the [connection log](#connection-log) (`/connection-log`) |
| Connection | Connect by address | — | Opens the [connect by address](home.md#connect-by-address) dialog |
| Connection | Scan network range | — | Opens the [scan](../transport/discovery.md#scanning) dialog: probe a range of addresses for AirChat devices |
| Connection | Look for contacts where they were last seen | `searchKnownRanges` (bool, default true) | Probe the /24 blocks of unreachable contacts' last addresses now and then ([discovery](../transport/discovery.md#scanning)) |
| Connection | Stay reachable in the background | `stayReachable` (default on) | Android only. Runs a [foreground service](../platforms/android.md#staying-reachable-in-the-background) with an ongoing notification so messages and calls arrive in the background |
| Connection | Battery optimisation is on | — | Android only, shown while AirChat isn't exempt from battery optimisation. Opens the system list to exempt it; re-checked on return |
| Connection | Keep running in the tray | `closeToTray` (default on) | Desktop only. Closing the window hides AirChat to the [tray](../platforms/desktop.md#system-tray); off, closing quits |
| Help | Can't see a device? | — | Opens the troubleshooter (`/troubleshoot`) |
| Help | Keyboard shortcuts | — | Desktop only. Lists the [shortcuts](../platforms/desktop.md#keyboard-shortcuts) |
| Help | What's new | `lastSeenVersion` | This version's section of `CHANGELOG.md` (bundled as an asset). Also shown once, automatically, on the first start after an update; a fresh install records its version and shows nothing |
| Help | About AirChat and licences | — | App name and the licences page, including the bundled Poppins font |

Message notifications are only ever shown while AirChat is in the
background (see [chat](chat.md#notifications)).

## Removed

- **1.1:** the "Auto accept / auto connect / auto advertise / auto discover"
  toggles, left over from the Android Nearby version. They did nothing on
  LAN; their stored values are ignored.
- **M3:** the separate desktop settings page. Its notifications switch
  saved a `notifications` value that was never used; it is ignored, and the
  new switch starts on.

## Connection log

`features/settings/connection_log_page.dart`, route `/connection-log`:
this run's connection events from `ConnectionService.connectionLog`, newest
first. Each entry has an icon for its kind (connected, closed, failed,
network change, server), its text and time, and how many times it happened
when retries repeated it. **Copy** puts the whole log on the clipboard as
text, one dated line per entry, for a problem report; **Clear** empties it.
What is logged is in the [transport overview](../transport/overview.md#connection-log).

## Tests

`test/features/whats_new/`: finding a version's section (no prefix
matches, Windows line endings), turning it into headings, bullets and
paragraphs, showing it once per update (also from 1.x), nothing for a
version without notes or when the version can't be read, and that the
repository's CHANGELOG has notes for the pubspec version or an
Unreleased section on top.

`test/features/settings/settings_screen_test.dart`: the main page shows
the profile card and every section and no options; on a phone each section
opens as its own page (`/settings/<section>`) and back returns; a switch
saves its setting; a new name shows on the profile card; an unknown
section redirects to `/settings`; on a wide window choosing a section
swaps the right pane without opening a page, and a section route selects
that section; the connection section shows whether this device can be
reached and opens the log, which lists entries and clears; tap targets,
labels and contrast on phone and wide.

`test/features/settings/theme_mode_picker_test.dart` checks that choosing a
mode updates the provider, saves it, and that values stored by v1.0 still
load. `battery_optimization_tile_test.dart` checks the tile hides when
AirChat is exempt or the check fails, opens the settings, and hides after
returning exempt.
