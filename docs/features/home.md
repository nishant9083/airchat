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
| `features/home/widgets/connect_by_address_dialog.dart` | **Connect by address**: IP and port of another device, and this device's own addresses to read out |

## What happens on start

1. `showDisplayNamePrompt` asks for a name if none is stored
   ([onboarding](onboarding.md)).
2. Discovery starts (`ConnectionService.startDiscovery`, via
   `connectionServiceProvider`).
3. The TCP server starts (`ConnectionService.startServer`).

The device list reads the transport's live list of discovered peers through
`connectionStateProvider`. When the app comes back from the background,
discovery is restarted. Tapping a chat opens `/chat/<peerId>` on phones
([navigation](../architecture/navigation.md)).

## Lists

- **Chats** come from `chatListProvider`: each peer with their latest message
  and unread count, most recently active first. Discovered devices you have
  never chatted with are listed above them; tapping one creates the peer
  (`ChatService.ensurePeer`) and opens the chat.
- **Calls** come from `callLogProvider`.
- Deleting a chat deletes the peer and, through the database's cascade, all
  of their messages.

## Connect by address

The link icon in the header (both layouts) opens a dialog for when a device
doesn't show up by itself. It validates the IP and port, connects
(`ConnectionService.connectToAddress`), creates the peer so it appears in
the chat list, and explains failures in plain words (nobody answered, not
AirChat, refused). It also lists this device's own addresses and port. See
[discovery](../transport/discovery.md#direct).

## Incoming events

`_setupEventListeners` subscribes to `discoveredDevicesStream` and updates
`connectionStateProvider.discovered`. Incoming messages and files are stored
by `ChatService` for the whole app lifetime (see
[storage](../data/storage.md#writing-chatservice)), whether or not the home
screen is showing.

## Lifecycle

- **Resumed:** clears notifications; after being hidden, restarts discovery
  so the peer list is fresh. Network changes are handled by the transport
  itself ([discovery](../transport/discovery.md#network-changes)).
- Other states are recorded in `connectionStateProvider.appState`, which
  `ChatService` checks to decide whether to notify and whether incoming
  messages count as read.

## Layout choice

Windows, macOS and Linux use the desktop layout; Android and iOS use mobile.
M3 replaces this with one adaptive layout based on window width.
