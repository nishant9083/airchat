# Home

The first screen. It lists chats, nearby devices and the call log, and it
connects network events to storage.

## Files

| File | Role |
|---|---|
| `features/home/home_screen.dart` | Stateful shell: starts discovery and the TCP server, stores incoming messages and files, shows notifications, handles app lifecycle. Chooses the mobile or desktop layout |
| `features/home/home_screen_mobile.dart` | Phone layout: tabs **Chats**, **Status** (placeholder, "coming soon") and **Calls**, plus a discovery button |
| `features/home/home_screen_desktop.dart` | Desktop layout: sidebar list with the chat open beside it |
| `features/home/widgets/exit_popup.dart` | "Exit App?" confirmation (closing ends all connections) |

## What happens on start

1. `showDisplayNamePrompt` asks for a name if none is stored
   ([onboarding](onboarding.md)).
2. Discovery starts (`ConnectionService.startDiscovery`).
3. The TCP server starts (`ConnectionService.startServer`).

## Incoming events

`_setupEventListeners` subscribes to:

| Stream | Action |
|---|---|
| `discoveredDevicesStream` | updates `ConnectionStateProvider.discovered` |
| `messageEventsStream` | creates the contact if new, appends a text message, notifies if the app is in the background. Call signalling messages only trigger the incoming-call notification |
| `fileEventsStream` | appends a file message in the "in progress" state ([storage](../data/storage.md#transfer-progress) tracks progress) |

`_userForEvent` creates the contact on first contact and keeps their display
name current.

## Lifecycle

- **Resumed:** clears notifications; after being hidden, restarts discovery
  so the peer list is fresh.
- Other states are recorded in `ConnectionStateProvider.appState`, which
  decides whether to show notifications.

## Layout choice

Windows, macOS and Linux use the desktop layout; Android and iOS use mobile.
M3 replaces this with one adaptive layout based on window width.
