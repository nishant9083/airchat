# Architecture overview

AirChat is a single Flutter app for Android, iOS, macOS, Windows and Linux.
All networking is written in Dart on top of `dart:io` sockets, so the same
code runs on every platform. There is no native networking code.

## Layers

```
┌──────────────────────────────────────────────────────────────┐
│ app/        startup, MaterialApp, theme, routes, UI state    │
├──────────────────────────────────────────────────────────────┤
│ features/   screens and their state (home, chat, calls, …)   │
│ shared/     widgets used by several features (media viewers) │
├──────────────────────────────────────────────────────────────┤
│ data/       database, repositories, ChatService, providers   │
├──────────────────────────────────────────────────────────────┤
│ transport/  discovery, connections, messages, files, calls   │
├──────────────────────────────────────────────────────────────┤
│ core/       crypto, storage setup, notifications, utilities  │
└──────────────────────────────────────────────────────────────┘
```

**Dependency rule:** a layer may import from layers **below** it, never above.

| Layer | May import | Must not import |
|---|---|---|
| `core/` | packages only | anything else in `lib/` (except `data/legacy`, for the v1 import box) |
| `transport/` | `core/` | `data/`, `features/`, `app/`, Flutter UI |
| `data/` | `core/`, `transport/` | `features/`, `app/` |
| `features/` | everything below, other features only through public widgets | — |
| `app/` | everything | — |

`transport/` doesn't know about chats or the database: it emits events
(`messageEventStream`, `fileEventStream`, `fileTransferProgressStream`) and
`data/` decides what to store. This keeps the networking code
testable without a UI or database (see
`test/transport/lan/lan_connection_service_test.dart`).

Screens reach the network only through `connectionServiceProvider` (one
`ConnectionService`, created in `bootstrap()`), never through statics or
singletons. Tests build their own `LanConnectionService` and
`ConnectionService` instances.

## Startup sequence

`lib/main.dart` calls `bootstrap()` (`lib/app/bootstrap.dart`), which returns
the Riverpod `ProviderContainer`, then runs `AirChatRoot` inside an
`UncontrolledProviderScope` with that container.

1. `WidgetsFlutterBinding.ensureInitialized()`
2. `MediaKit.ensureInitialized()` and `JustAudioMediaKit.ensureInitialized()`
   for audio/video playback on all platforms.
3. **Settings:** `Hive.initFlutter()` (on Windows, `%LOCALAPPDATA%\AirChat`,
   where v1.0 stored data), adapters registered, `settings` box opened. A
   random `userId` is created on first launch, and so is the device's
   identity key (`identitySeed`, see
   [encryption](../security/encryption.md#identity-keys)).
4. **Database:** `AppDatabase.open()`. On first start of 1.2 the v1 chat
   history is imported from Hive (see
   [storage](../data/storage.md#importing-v1-history)). Then
   `recoverAfterRestart()` pauses transfers left unfinished and puts unsent
   texts back in the outbox.
5. **Transport:** a `ConnectionService` is created around a new
   `LanConnectionService`. `configureSecurity` gives it the identity key and
   a `DbPeerTrust` backed by the database, so it speaks protocol v2.
6. **Notifications:** `NotificationUtil.initialize()`. On Android 13+ this
   asks for notification permission.
7. **Chat service:** `ChatService` is created with the repositories, the
   network transport and hooks that read UI state, then started. From here on
   it stores every incoming message, file, transfer update and receipt, and
   asks the transport to reconnect to peers with queued messages.
8. The `ProviderContainer` is created with the database, connection
   service, chat service and identity key as overrides.

`AirChatRoot` (`lib/app/app.dart`) wraps the app in `CallEventListener` and
builds `MaterialApp.router` with the router from `routerProvider` (see
[navigation](navigation.md)). The first screen, `HomeScreen`, asks for a display name
if none is set, then starts discovery and the TCP server.

## State management

[Riverpod](https://riverpod.dev) (`flutter_riverpod` 3).

**Data** comes from stream providers in `data/providers.dart`, backed by
Drift queries; see [storage](../data/storage.md#reading-providers). Writes
go through `chatServiceProvider`.

**UI state** is still held in `ChangeNotifier`s, exposed with Riverpod's
`ChangeNotifierProvider` (from `flutter_riverpod/legacy.dart`) so screens
use one API:

| Provider | Class | Holds |
|---|---|---|
| `connectionStateProvider` | `ConnectionStateProvider` | discovered and connected peers (read live from the transport), the open chat, app lifecycle state; notifies when a peer appears, leaves, connects or disconnects |
| `callStateProvider` | `CallStateProvider` | current call state, direction, timer, ringtone; writes the call log through `ChatService` |
| `themeModeProvider` | `ThemeProvider` | light / dark / system theme choice |

Services are plain providers overridden at startup: `connectionServiceProvider`
(`transport/connection_service.dart`), `chatServiceProvider`,
`appDatabaseProvider`, `deviceIdentityProvider`, and `routerProvider`
(`app/router.dart`).

Widgets are `ConsumerWidget` / `ConsumerStatefulWidget` and use
`ref.watch` to rebuild and `ref.read` in callbacks. Tests override providers
with in-memory databases or fakes.

## Events from the network

```
LanConnectionService ──messageEventStream──▶ ChatService ──▶ database
                     ──fileEventStream─────▶ ChatService ──▶ database
                     ──fileTransferProgress▶ ChatService ──▶ database
                     ──connectedPeerIds────▶ ConnectionStateProvider ──▶ UI
                     ──discoveredPeers─────▶ ConnectionStateProvider ──▶ UI
ConnectionService.callEvents ──────────────▶ CallEventListener ──▶ CallStateProvider
database ──Drift streams──▶ data/providers.dart ──▶ UI
```

## Related

- [Project structure](project-structure.md)
- [Transport overview](../transport/overview.md)
