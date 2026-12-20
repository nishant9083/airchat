# Design system

AirChat uses Material 3. Everything visual comes from one place,
`lib/app/theme/`, so screens never pick colours, sizes or fonts themselves.

## Colour

`AirChatTheme.light()` / `AirChatTheme.dark()` (`app/theme/app_theme.dart`)
build the whole theme from **one seed colour** with
`ColorScheme.fromSeed`:

- the brand colour, the logo blue `#005CAE` (`AirChatTheme.brandSeed`, the
  same blue as `Brand.blue`). It uses the *vibrant* scheme variant, so in
  light mode `primary` is the logo blue (`#005EB2`, a tone away from
  `#005CAE`) instead of a greyed-out version of it; or
- the **system accent** when *Settings → Appearance → Match system colours* is on. That
  is the wallpaper-based colour on Android 12+, and the accent colour on
  Windows, macOS and Linux (GTK). `loadSystemAccent()` reads it once at
  startup into `systemAccentProvider`. Where the platform has none (iOS,
  older Android), the switch is hidden and the brand colour is used. A
  system accent uses the standard *tonal spot* variant, which softens
  loud wallpaper colours.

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
| `outgoingBubble` / `onOutgoingBubble` | messages you sent: `primary` / `onPrimary` in light mode, `primaryContainer` / `onPrimaryContainer` in dark (a deep tone in both, so white text and a light read tick work) |
| `incomingBubble` / `onIncomingBubble` | messages you received (`surfaceContainerHigh` / `onSurface`) |
| `tickSent`, `tickRead` | ✓ / ✓✓ and blue ✓✓ on the page background (chat list, stickers) |
| `tickReadOnBubble` | read ✓✓ inside a sent bubble and on photos: a light cyan |
| `online`, `available` | presence dot: connected, or on the network |
| `failed` | "Failed · Tap to retry" |

```dart
final chat = ChatColors.of(context);
Container(color: chat.outgoingBubble, child: Text('Hi', style: TextStyle(color: chat.onOutgoingBubble)));
```

`test/app/theme/app_theme_test.dart` checks, for the brand colour and five
sample accents in light and dark, that bubble text meets WCAG AA (4.5:1)
and ticks, presence and errors meet 3:1 against the background. Inside
a sent bubble, the time (75 % of the text colour) and the read tick also
meet 3:1.

## Chat background

Behind the messages of every chat (`ChatWallpaperView`,
`app/theme/chat_wallpaper.dart`), chosen in *Settings → Appearance* and
held by `chatWallpaperProvider` (`app/providers/wallpaper_provider.dart`):

| Choice | Looks like |
|---|---|
| **Doodles** (default) | Small line icons (chat, heart, camera, Wi-Fi…) in `primary` at 8 % (10 % in dark) on `surface`, slightly turned. `DoodlePainter` places them once with a fixed seed in a 220 px tile that repeats without seams |
| **Plain** | `surface` |
| **Blue, Green, Sand, Rose, Violet** | The colour at 13 % (16 % in dark) over `surface`, so it suits both modes and any theme colour |
| **Photo** | The user's photo, cropped to fill, darkened by 40 % in dark mode. Copied to `<app data>/wallpaper/` (next to the database), stored by file name. If it can't be read, the doodles show instead |

It paints in its own layer (`RepaintBoundary`), so scrolling doesn't
repaint it. To keep everything readable on any background:

- in light mode, on a colour or photo, received bubbles are white
  (`ChatWallpaperColors` overrides `ChatColors.incomingBubble` with
  `surfaceContainerLowest`); the previews in Settings do the same;
- text under bubbles ("Waiting for connection", transfers, failures) sits
  on a translucent `surface` pill (`StatusPill`);
- day chips, app notices, reactions and the empty-chat card are opaque.

Search results show on the plain page colour.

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

Motion uses the framework's Material 3 `Durations` and `Easing`. Every
animation below is skipped (shown at its end) when the system asks for
reduced motion (`MediaQuery.disableAnimationsOf`).

| Where | What moves |
|---|---|
| New message in an open chat | Opens room at the bottom so older messages glide up, while it rises and fades in from its side (`_ArrivingMessage` in `chat_view.dart`, `Durations.medium2`, ease-out cubic). Only messages that arrive below the newest one shown (`_Arrivals`); opening a chat, loading older messages and messages that sort into the past (a peer's clock behind) don't move |
| Delivery tick | ✓ → ✓✓ → blue ✓✓ pops in over the old one (`BubbleMeta`, `AnimatedSwitcher`, scale from 0.5 with ease-out back) |
| Chat header status | Crossfades between *Connected*, *typing* and *Last seen…*; while typing, three dots rise in turn (`TypingDots`, `shared/widgets/typing_dots.dart`, hidden from screen readers) |
| Reaction chips | Pop in with an elastic scale |
| Empty and error screens | Fade in while rising 12 px (`EntranceFade`) |
| Pages | Android: predictive back. iPhone, Mac: the native slide. Windows, Linux: Android's fade-through (`FadeForwardsPageTransitionsBuilder`), set in `AirChatTheme.build`. Photos open with a fade and grow out of their bubble (Hero) |

Component themes (app bar, inputs, buttons, cards, list tiles, navigation
bar and rail, FAB, dialogs, bottom sheets, snack bars, dividers, tooltips)
are set once in `AirChatTheme.build`. Don't restyle them per screen.

## Sheets, panels and dialogs

Bottom sheets are for phones. On desktop (`isDesktop`, by platform, not
window width) the same content opens another way. A sheet from the bottom
edge is centred on the whole window there, away from the button that opened
it, and its drag handle does nothing with a mouse.

| On phones | On desktop | Used for |
|---|---|---|
| Bottom sheet | **Anchored panel** beside the button or message that opened it: `showAnchoredPanel` (`shared/widgets/anchored_panel.dart`). Above the anchor if it fits, else below; lined up with the anchor's left edge, or its right edge in the right half of the window; kept inside the window and shrunk to fit. Rounded 16, elevation 3, no drag handle; Esc or a click outside closes it | The attach sheet, the reaction emoji picker |
| Bottom sheet | Dialog | Static content: *My QR code* |
| — | — | The voice-note recorder lives in the composer on both |

A new sheet should do the same: pass the opening button's context as the
anchor, and keep the content in one widget used by both.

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

## Avatars

`PeerAvatar` shows a contact's first character (a whole emoji, not half
of one) on a colour picked from their name: one of eight hues (blue,
teal, green, amber, orange, pink, purple, indigo), turned into a theme
container and its letter colour with `ColorScheme.fromSeed` (vibrant
pastels in light mode, the calmer tonal spot in dark). The name is hashed
with FNV-1a after trimming and lower-casing, so a contact keeps the same
colour on every screen (chat list, chat header, contact info, call
screens) and every start. Every pair meets 4.5:1
(`test/shared/widgets/peer_avatar_test.dart`).

## Empty and error screens

`EmptyState` (`shared/widgets/empty_state.dart`): a picture, a title, a
line of explanation and an optional action, centred and at most 360 wide.
The picture is `EmptyIcon`, the icon in a circle of `primaryContainer`
with a fainter ring (error screens, `error: true`, use
`errorContainer`; in dark mode the circle is mixed into the page so it
stays calm), or an `illustration` (the logo on the desktop's "pick a
chat" pane). It fades in while rising 12 px (`EntranceFade`), not at all
when the system asks for reduced motion. Used by the chat list, Nearby,
Calls, Share, the chat's media gallery tabs and, as `EmptyIcon` on a
card, the empty chat.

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
