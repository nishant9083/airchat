# Design system

AirChat uses Material 3. Everything visual comes from one place,
`lib/app/theme/`, so screens never pick colours, sizes or fonts themselves.

## Colour

`AirChatTheme.light()` / `AirChatTheme.dark()` (`app/theme/app_theme.dart`)
build the whole theme from **one seed colour** with
`ColorScheme.fromSeed`:

- the brand colour, deep muted blue `#1B3C53` (`AirChatTheme.brandSeed`), or
- the **system accent** when *Settings → Appearance → Match system colours* is on. That
  is the wallpaper-based colour on Android 12+, and the accent colour on
  Windows, macOS and Linux (GTK). `loadSystemAccent()` reads it once at
  startup into `systemAccentProvider`. Where the platform has none (iOS,
  older Android), the switch is hidden and the brand colour is used.

Use colour **roles**, never literal colours:

| Need | Use |
|---|---|
| Page background | `colorScheme.surface` |
| Grouped content (cards, lists) | `surfaceContainerLow` … `surfaceContainerHighest` |
| Main action, selected state | `primary` / `onPrimary`, `primaryContainer` / `onPrimaryContainer` |
| Secondary text, icons | `onSurfaceVariant` |
| Lines | `outlineVariant` |
| Errors | `error` / `onError` |

Chat-specific colours are a theme extension, `ChatColors`
(`app/theme/chat_colors.dart`), derived from the scheme:

| Field | Used for |
|---|---|
| `outgoingBubble` / `onOutgoingBubble` | messages you sent (`primary` / `onPrimary`) |
| `incomingBubble` / `onIncomingBubble` | messages you received (`surfaceContainerHigh` / `onSurface`) |
| `tickSent`, `tickRead` | ✓ / ✓✓ and blue ✓✓ |
| `online`, `available` | presence dot: connected, or on the network |
| `failed` | "Failed · Tap to retry" |

```dart
final chat = ChatColors.of(context);
Container(color: chat.outgoingBubble, child: Text('Hi', style: TextStyle(color: chat.onOutgoingBubble)));
```

`test/app/theme/app_theme_test.dart` checks, for the brand colour and five
sample accents in light and dark, that bubble text meets WCAG AA (4.5:1)
and ticks, presence and errors meet 3:1 against the background.

## Type

The font is **Poppins**, bundled in `assets/fonts/poppins/` (Regular,
Medium, SemiBold, Bold) under the SIL Open Font License. Its licence is
registered on the licences page at startup. Text renders the same offline:
1.x downloaded the font at runtime with `google_fonts`.

Use the text theme's roles (`textTheme.titleLarge`, `bodyMedium`,
`labelSmall`, …) instead of literal sizes.

## Spacing, shape and motion

`app/theme/tokens.dart`:

| | Values |
|---|---|
| `Spacing` | `xxs` 2, `xs` 4, `s` 8, `m` 12, `l` 16, `xl` 24, `xxl` 32, `xxxl` 48 |
| `Radii` | `s` 8, `m` 12, `l` 16, `xl` 24, `full`; plus `smallAll` … `extraLargeAll` |

Motion uses the framework's Material 3 `Durations` and `Easing`.

Component themes (app bar, inputs, buttons, cards, list tiles, navigation
bar and rail, FAB, dialogs, bottom sheets, snack bars, dividers, tooltips)
are set once in `AirChatTheme.build`. Don't restyle them per screen.

## Layout

Layouts switch on the **window size class**, not the platform
(`shared/layout/window_size.dart`, Material 3 breakpoints):

| Class | Width | Layout |
|---|---|---|
| `compact` | < 600 | one pane, bottom navigation |
| `medium` | 600–839 | one pane, navigation rail |
| `expanded` | 840–1199 | list and detail side by side |
| `large` | ≥ 1200 | list and detail, room for a side panel |

```dart
if (context.windowSize.showsTwoPanes) { ... }
```

So a narrow desktop window gets the phone layout and a tablet the wide one.

## Times and lengths of time

All in `shared/format/time_format.dart`, so every screen says it the same
way:

- **Time of day:** 12-hour clock, `2:05 PM`, always in the device's
  current time zone (times are stored as instants and converted to local
  time when shown).
- **Dates:** `Today`, `Yesterday`, the weekday this week, `3 December` this
  year, else `3 December 2025` (day separators); `3/12/2026` in lists.
- **A running time or a media length** (call timer, voice notes, video
  length and seek bar): like a clock, `0:42`, `12:05`, `1:02:05`.
- **An amount of time in words** (call lengths in the log, time left on a
  transfer): `45 sec`, `3 min 20 sec`, `1 hr 5 min`; estimates drop the
  seconds once over a minute (`3 min left`).

File names made from a time (photos, voice notes) keep a sortable 24-hour
stamp; they aren't shown as times.

## Accessibility

- Every screen keeps to Flutter's accessibility guidelines, checked in
  widget tests with `meetsGuideline`: tap targets at least 48×48
  (`androidTapTargetGuideline`), every tappable thing labelled
  (`labeledTapTargetGuideline`), and text contrast of at least 4.5:1
  (`textContrastGuideline`). Covered: home (phone and desktop widths),
  chat, welcome flow, troubleshooter.
- Bubble colours are checked against WCAG AA separately
  (`chat_colors_test.dart`).
- Icon-only buttons have tooltips, which double as screen-reader labels;
  headings on new screens are marked `Semantics(header: true)`.
- The voice-note waveform is a screen-reader slider (increase/decrease
  seek by 10%).

## Status

- **Step 1:** theme, tokens and breakpoints.
- **Step 2:** home, chat and settings are one adaptive layout built on
  them, with no hard-coded colours. Fixed colours remain only where they
  sit on top of photos and video (play buttons, progress over media).
- Still to restyle: the calling screen and the desktop call window (with
  M4's new calls) and the media viewers. Step 7 replaced the first-run
  name prompt with the [welcome flow](../features/onboarding.md).
