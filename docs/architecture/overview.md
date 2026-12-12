# Architecture overview

AirChat is a single Flutter app for Android, iOS, macOS, Windows and Linux.
All networking is written in Dart on top of `dart:io` sockets, so the same
code runs on every platform. There is no native networking code.

## Layers

```
┌──────────────────────────────────────────────────────────────┐
│ app/        MaterialApp, theme, routes, app-wide providers   │
├──────────────────────────────────────────────────────────────┤
│ features/   screens and their state (home, chat, calls, …)   │
│ shared/     widgets used by several features (media viewers) │
├──────────────────────────────────────────────────────────────┤
│ data/       stored models (Hive) and persistence services    │
├──────────────────────────────────────────────────────────────┤
│ transport/  discovery, connections, messages, files, calls   │
├──────────────────────────────────────────────────────────────┤
│ core/       crypto, storage setup, notifications, utilities  │
└──────────────────────────────────────────────────────────────┘
```

**Dependency rule:** a layer may import from layers **below** it, never above.

| Layer | May import | Must not import |
|---|---|---|
| `core/` | packages only | anything else in `lib/` (except `data/models`, for box typing) |
| `transport/` | `core/` | `data/`, `features/`, `app/`, Flutter UI |
| `data/` | `core/`, `transport/` | `features/`, `app/` |
| `features/` | everything below, other features only through public widgets | — |
| `app/` | everything | — |

`transport/` doesn't know about chats or the database: it emits events
(`messageEventStream`, `fileEventStream`, `fileTransferProgressStream`) and
`features/` and `data/` decide what to store. This keeps the networking code
testable without a UI or database (see
`test/transport/lan/lan_connection_service_test.dart`).

> **Known exceptions (to be removed in M2):** `app/providers/connection_state_provider.dart`
> reads `LanConnectionService` directly, and some screens call the static
> `ConnectionService` facade. M2 replaces both with Riverpod providers and
> repositories.

## Startup sequence

`lib/main.dart` calls `bootstrap()` (`lib/app/bootstrap.dart`), then runs
`AirChatRoot`.

1. `WidgetsFlutterBinding.ensureInitialized()`
2. `MediaKit.ensureInitialized()` and `JustAudioMediaKit.ensureInitialized()`
   for audio/video playback on all platforms.
3. **Storage:** `Hive.initFlutter()`. On Windows the path is changed to
   `%LOCALAPPDATA%\AirChat`, where v1.0 stored data. Then the adapters are
   registered and the `settings` and `chat_users` boxes are opened. A random
   `userId` is created on first launch.
4. **Notifications:** `NotificationUtil.initialize()`. On Android 13+ this
   asks for notification permission.
5. **Call overlay:** `DraggableOverlayService.initialize(navigatorKey)`.
6. **Transfer tracker:** `TransferTracker.instance.start()` begins saving
   file-transfer progress (see [storage](../data/storage.md#transfer-progress)).

`AirChatRoot` (`lib/app/app.dart`) registers the providers, wraps the app in
`CallEventListener`, and builds `MaterialApp`. The first screen, `HomeScreen`,
asks for a display name if none is set, then starts discovery and the TCP
server.

## State management

The app uses `provider` with `ChangeNotifier`s:

| Provider | Holds |
|---|---|
| `ConnectionStateProvider` | discovered peers, the open chat, app lifecycle state; notifies when a peer connects or disconnects |
| `CallStateProvider` | current call state, direction, timer, ringtone |
| `ThemeProvider` | light / dark / system theme choice |

Chat data is read straight from Hive with `box.listenable()`.

M2 moves to Riverpod and a repository layer.

## Events from the network

```
LanConnectionService ──messageEventStream──▶ HomeScreen ──▶ Hive (chat_users)
                     ──fileEventStream─────▶ HomeScreen ──▶ Hive
                     ──fileTransferProgress▶ TransferTracker ──▶ Hive
                     ──connectedPeerIds────▶ ConnectionStateProvider ──▶ UI
ConnectionService.callEventsStream ────────▶ CallEventListener ──▶ CallStateProvider
```

## Related

- [Project structure](project-structure.md)
- [Transport overview](../transport/overview.md)
