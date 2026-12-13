# Navigation

AirChat navigates with [go_router](https://pub.dev/packages/go_router). The
routes live in `lib/app/router.dart`.

## Pages

| Path | Page | Notes |
|---|---|---|
| `/` | `HomeScreen` | Phone or desktop layout, chosen by platform |
| `/settings` | `SettingsScreen` on phones, `DesktopSettingsPage` on desktop | |
| `/chat/<peerId>` | `ChatScreen` | Phones. On desktop the chat opens in a pane of the home screen instead |
| `/call/<peerId>?name=<name>` | `CallScreen` | The full calling screen (phones). On desktop calls use the floating window |
| `/media` | `FullScreenImageViewer` or `VideoViewer` | Needs a `MediaViewerArgs` as `extra`; without one it redirects home |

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

`push` completes when the page is popped. The phone home screen relies on
this to clear "chat open" (used for read receipts and notifications) when
you leave a chat.

Dialogs and bottom sheets still use `showDialog` / `Navigator.pop`, which
work as before inside go_router.

## Outside the page tree

The in-call banner is drawn by `MaterialApp.router`'s `builder`, above the
navigator, so it has no `GoRouter` in its context. It reads the router from
`routerProvider` instead:

```dart
ref.read(routerProvider).push(AppRoutes.callOf(peer));
```

The floating desktop call window (`DraggableOverlayService`) is inserted
into the root navigator's overlay. Callers pass the overlay in. Pages use
`Overlay.of(context, rootOverlay: true)`, and the banner uses the router's
navigator. There is no global navigator key.

## Tests

`test/app/router_test.dart` checks that every page path resolves and that
peer ids and names survive encoding. `createRouter(initialLocation:)`
builds a router for widget tests.
