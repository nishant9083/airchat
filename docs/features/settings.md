# Settings

## Files

| File | Role |
|---|---|
| `features/settings/settings_screen.dart` | Mobile settings: display name, theme |
| `features/settings/desktop_settings.dart` | Desktop settings page: display name, theme, notifications toggle |
| `features/settings/widgets/theme_mode_picker.dart` | Light/Dark/System picker and the *Match system colours* switch, shared by both screens |

## Options

| Option | Stored as | Effect |
|---|---|---|
| Display name | `displayName` | Sent in discovery and messages. Other devices see it after discovery restarts |
| Theme | `themeMode` | Applied immediately through `themeModeProvider` |
| Match system colours | `useSystemColors` | Builds the colours from the platform accent instead of the brand blue. Shown only where the platform has an accent (Android 12+, Windows, macOS, Linux). See [design system](../architecture/design-system.md) |
| Notifications (desktop) | `notifications` | Stored only; not yet used to suppress notifications |

## Removed in 1.1

The "Auto accept / auto connect / auto advertise / auto discover" toggles
were left over from the Android Nearby version and did nothing on LAN.
Their stored values are ignored.

## Tests

`test/features/settings/theme_mode_picker_test.dart` checks that choosing a
mode updates the provider, saves it, and that values stored by v1.0 still
load.
