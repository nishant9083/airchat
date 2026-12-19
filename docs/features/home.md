# Home

The first screen: chats, nearby devices and the call log, in one layout that
adapts to the window. It also starts discovery and the TCP server and
follows the app lifecycle.

## Files

| File | Role |
|---|---|
| `features/home/home_screen.dart` | Starts discovery and the TCP server, handles app lifecycle, and shows `HomeShell` |
| `features/home/home_shell.dart` | The adaptive layout: navigation, search, the list and (on wide windows) the open chat |
| `features/home/widgets/chat_list.dart` | **Chats**: conversations with presence, last message, time and unread count |
| `features/home/widgets/nearby_list.dart` | **Nearby**: devices on the network, the discovery switch, connect by address |
| `features/home/widgets/call_log_list.dart` | **Calls**: call history with call-back buttons |
| `features/home/widgets/empty_state.dart` | Icon, title, explanation and action for empty lists |
| `features/home/widgets/connect_by_address_dialog.dart` | **Connect by address**: IP and port of another device, and this device's own addresses to read out |

## Layout

The layout depends only on the window's width
([window size classes](../architecture/design-system.md#layout)), not on the
platform, so a phone in landscape, a tablet and a narrow desktop window all
get what fits:

| Width | Navigation | Content |
|---|---|---|
| Compact (< 600) | Bottom navigation bar; app bar with settings | The list; a chat opens as its own page (`/chat/<peerId>`) |
| Medium (600–839) | Navigation rail, settings at the bottom | The list; chats open as pages |
| Expanded (840–1199) | Rail | List (360 wide) and the open chat side by side |
| Large (≥ 1200) | Rail | As expanded; tapping the chat's name (or ⋮ → *Contact info*) shows contact info in a third pane |

On two-pane layouts **Esc** closes the open chat. If the window becomes too
narrow for two panes, the open chat is hidden and the list shows again.

The **Chats** destination carries a badge with the total unread count
(`unreadTotalProvider`). A search bar above each list filters it by name;
switching destination clears it.

On Android, **Back** on the home screen first ends a selection, then
returns to Chats, then sends AirChat to the background like the Home
button (`lib/app/android/background.dart`, `moveTaskToBack` over the
`airchat/app` channel). It keeps running and stays reachable; swiping it
away from recent apps quits.

## Lists

- **Chats** (`chatListProvider`): each contact with an avatar and presence
  dot (green connected, accent colour on the network), the last message
  (with an icon for photos, videos, audio, files and calls, and "You:" for
  your own), the time and the unread count. **Pinned** chats come first
  (the latest pinned on top) with a pin icon, then the most recently
  active.

  **Selecting chats**, like other messengers: long-press (or right-click)
  a chat to select it; a tick appears on its avatar. While any are
  selected, tapping a chat selects or unselects it instead of opening it,
  and the top bar (on wide windows, the bar above the list) shows how many
  with their actions:

  | Action | What it does |
  |---|---|
  | **Pin** / **Unpin** | Pins the selected chats to the top, or unpins them when all are pinned (`ChatService.setPinned`). At most 3 chats are pinned; going over says so and pins none. Pinning one that is pinned already keeps its place |
  | **Delete** | One confirmation for all ("Delete 2 chats?", optionally with their media); deletes the conversations and contacts (`ChatService.deleteChat`). A contact reappears if the device connects again. Deleting the chat open beside the list closes it |
  | ⋮ **Select all** | Selects every chat shown (with a search, the matches). Hidden when all are selected |
  | ⋮ **Mark as read** | Marks the selected chats read (and sends read receipts). Only shown when one has unread messages |
  | ⋮ **Clear chat(s)** | One confirmation, then removes the messages but keeps the chats |

  **×**, **Back** or **Esc** (desktop) ends the selection; so does
  switching tabs. Selected chats that disappear (deleted from the open
  chat) drop out of the selection.
- **Nearby**: every device announcing itself on the network, plus connected
  devices that don't announce (for example connected by address); connected
  first, then by name. Tapping one adds it as a contact
  (`ChatService.ensurePeer`) and opens the chat. The **Find devices** switch
  starts and stops discovery; when off, other devices can still connect to
  this one. If discovery fails to start, an error card offers **Retry**.
  Below the list (or in the empty state): **Scan code** (phones and macOS),
  **My code** and **Connect by address**; see [QR codes](qr.md). **Can't see a device?** opens the
  [troubleshooter](troubleshooter.md).
- **Calls** (`callLogProvider`): voice and video calls, outgoing, incoming,
  missed (in red) and not answered, with duration and time ("Video call ·
  2 min", "Voice call · 1 min 5 sec", "Missed voice call"). Tapping opens the chat; the button at the
  end (a phone or a camera) calls back the same way.

Opening a chat with a device that is on the network but not connected
starts connecting in the background. The chat opens straight away, since
messages wait in the outbox until the connection is up.

## Connect by address

From **Nearby** (and Settings → Connection) a dialog connects to a device by IP
and port when it doesn't show up by itself. It validates the address,
connects (`ConnectionService.connectToAddress`), and explains failures in
plain words (nobody answered, not AirChat, refused). It also lists this
device's own addresses and port. See
[discovery](../transport/discovery.md#direct).

## What happens on start

Home is only reached once a name is saved: before that the router shows
the [welcome flow](onboarding.md).

1. Discovery starts (`ConnectionService.startDiscovery`, via
   `connectionServiceProvider`).
2. The TCP server starts (`ConnectionService.startServer`).

Incoming messages and files are stored by `ChatService` for the whole app
lifetime (see [storage](../data/storage.md#writing-chatservice)), whether or
not the home screen is showing.

## Lifecycle

- **Resumed:** clears notifications; after being hidden, restarts discovery
  so the device list is fresh. Network changes are handled by the transport
  itself ([discovery](../transport/discovery.md#network-changes)).
- Other states are recorded in `connectionStateProvider.appState`, which
  `ChatService` checks to decide whether to notify and whether incoming
  messages count as read.

## Tests

`test/features/home/home_shell_test.dart` renders the shell at phone, tablet
and desktop widths over an in-memory database: the navigation used at each
size, the empty states, opening a chat beside the list (which clears its
unread count) and search; selecting chats by long-press and tap (taps don't
open while selecting), the bar's actions and menu (Select all, Mark as
read, Clear chats), Back ending the selection, pinning moving a chat to the
top with a pin and unpinning putting it back, and deleting two chats with
one confirmation on a wide window. `test/data/pinning_test.dart`: pinned
order (latest pinned on top, re-pinning keeps the place, unpinning) and
the limit of three. `test/data/migration_test.dart` also upgrades a schema
2 database to 3.
