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

## Lists

- **Chats** come from `chatListProvider`: each peer with their latest message
  and unread count, most recently active first. Discovered devices you have
  never chatted with are listed above them; tapping one creates the peer
  (`ChatService.ensurePeer`) and opens the chat.
- **Calls** come from `callLogProvider`.
- Deleting a chat deletes the peer and, through the database's cascade, all
  of their messages.

## Incoming events

`_setupEventListeners` subscribes to `discoveredDevicesStream` and updates
`connectionStateProvider.discovered`. Incoming messages and files are stored
by `ChatService` for the whole app lifetime (see
[storage](../data/storage.md#writing-chatservice)), whether or not the home
screen is showing.

## Lifecycle

- **Resumed:** clears notifications; after being hidden, restarts discovery
  so the peer list is fresh.
- Other states are recorded in `connectionStateProvider.appState`, which
  `ChatService` checks to decide whether to notify and whether incoming
  messages count as read.

## Layout choice

Windows, macOS and Linux use the desktop layout; Android and iOS use mobile.
M3 replaces this with one adaptive layout based on window width.
