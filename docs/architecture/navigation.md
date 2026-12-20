# Navigation

AirChat navigates with [go_router](https://pub.dev/packages/go_router). The
routes live in `lib/app/router.dart`.

## Pages

| Path | Page | Notes |
|---|---|---|
| `/` | `HomeScreen` | One adaptive layout for every window size ([home](../features/home.md#layout)) |
| `/settings` | `SettingsScreen` | The profile card and the list of sections. On wide windows (two panes) the list and the open section side by side |
| `/settings/<section>` | `SettingsScreen(section:)` | One section (`profile`, `appearance`, `notifications`, `media`, `connection`, `help`) as a page; on a wide window, the list with that section selected. An unknown name redirects to `/settings`. Opened with `context.openSettings(section)` |
| `/chat/<peerId>` | `ChatScreen` | Windows narrower than 840. Wider windows show the chat beside the list instead, without a route |
| `/call/<peerId>?name=<name>` | `CallScreen` | The full calling screen (phones). On desktop calls use the floating window |
| `/welcome` | `WelcomePage` | First run; every route redirects here until a name is saved ([onboarding](../features/onboarding.md)) |
| `/troubleshoot` | `TroubleshootPage` | "Can't see a device?"; `context.openTroubleshooter()` ([troubleshooter](../features/troubleshooter.md)) |
| `/gallery/<peerId>` | `ChatGalleryPage` | A chat's media, files and voice notes; `context.openGallery(peerId)` |
| `/contact/<peerId>` | `ContactInfoPage` | Contact info as a page when the window has no room for the side pane; `context.openContactInfo(peerId)` |
| `/scan` | `ScanCodePage` | The camera, scanning a QR code; `context.scanCode()` completes with the `ContactCode` or null. See [QR codes](../features/qr.md) |
| `/media` | `MediaViewer` | Photos and videos together; needs a `MediaViewerArgs` (items, start, chat) as `extra`, without one it redirects home. A see-through page that fades, so the chat shows behind drag-to-close |

Peer ids and names are URL-encoded in paths (`AppRoutes.chatOf`,
`AppRoutes.callOf`), so any id is safe.

## Opening a page

Screens use the typed helpers on `BuildContext`, not path strings:

```dart
await context.openChat(peerId);          // completes when the chat is closed
unawaited(context.openCall(callPeer));
await context.openSettings();
unawaited(context.openMedia(MediaViewerArgs(paths: paths, initialIndex: i)));
```

`push` completes when the page is popped. Which chat is on screen (used
for read state) is recorded by `ChatView` itself when it appears and
disappears, so it is right whether the chat is a page or a pane.

Dialogs, bottom sheets and anchored panels (`showAnchoredPanel`, a
`PopupRoute`) still use `showDialog` / `Navigator.pop`, which work as before
inside go_router.

## Outside the page tree

The in-call banner is drawn by `MaterialApp.router`'s `builder`, above the
navigator, so it has no `GoRouter` in its context. It reads the router from
`routerProvider` instead:

```dart
ref.read(routerProvider).push(AppRoutes.callOf(peer));
```

To show a call, use `presentCall(ref, peer, video:)`
(`features/calls/call_window.dart`). It opens the call page on phones and
for video calls, and otherwise shows the floating desktop call window.
That window is state (`callWindowProvider`), drawn by `CallWindowLayer`
next to the call banner, above the navigator. The layer has its own
`Overlay` for tooltips, and taps on its empty space reach the page below.
There is no global navigator key, and nothing inserts overlay entries by
hand.

## Tests

`test/app/router_test.dart` checks that every page path resolves and that
peer ids and names survive encoding. `createRouter(initialLocation:)`
builds a router for widget tests.
