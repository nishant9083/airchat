# Storage

AirChat keeps everything on the device:

- **Chat history** in an SQLite database, accessed through
  [Drift](https://drift.simonbinder.eu/): `airchat.sqlite`.
- **Settings** in a small Hive box (`hive_ce`), because they are read
  synchronously at startup.
- **Sent and received files** in a folder.

Up to 1.1, chat history was also in Hive. On first start, 1.2 copies it into
the database once (see [Importing v1 history](#importing-v1-history)).

## Layers

```
features/ ──read──▶ data/providers.dart (Riverpod StreamProviders)
    │                      │
    └──write──▶ ChatService ─▶ PeerRepository / MessageRepository ─▶ AppDatabase
                    ▲
transport/ ─events──┘ (through ConnectionServiceTransport)
```

| File | Role |
|---|---|
| `data/db/tables.dart` | Table definitions and the stored enums |
| `data/db/app_database.dart` | `AppDatabase`: opening, schema version, migrations |
| `data/repositories/peer_repository.dart` | Peers: create on first contact, keep name and last-seen current, delete |
| `data/repositories/message_repository.dart` | Messages: insert, delivery and transfer updates, read state, delete, and the queries behind the chat list, conversations, shared media and call log |
| `data/chat_service.dart` | **The only writer of chat history.** Stores incoming messages and files, sends text and attachments, saves transfer progress, logs calls, marks chats read, deletes |
| `data/connection_service_transport.dart` | Connects `ChatService` to the network (`ConnectionService`) |
| `data/providers.dart` | Riverpod providers the UI watches |
| `data/legacy/` | The v1 Hive models and the one-time importer |

Screens never write to the database directly: they call `ChatService` and
watch providers. Every query is a stream, so the UI updates by itself when
anything changes.

## Tables

### `peers`

| Column | Type | Notes |
|---|---|---|
| `id` | text, primary key | the peer's `userId` |
| `display_name` | text | updated whenever the peer sends a name |
| `last_seen_at` | datetime | last message, file or call |
| `created_at` | datetime | default now |
| `identity_key` | blob, nullable | long-term key, once transport v2 provides one |
| `verified` | bool | default false; set by QR / safety-number verification (planned) |

### `messages`

| Column | Type | Notes |
|---|---|---|
| `peer_id` | text → `peers.id` | **on delete cascade**: deleting a peer deletes their messages |
| `id` | text | message id; primary key is `(peer_id, id)` |
| `outgoing` | bool | sent by this device |
| `kind` | text enum `MessageKind` | `text`, `image`, `video`, `audio`, `file`, `call` |
| `body` | text | message text; `Incoming` / `Outgoing` for calls |
| `created_at` | datetime | |
| `delivery` | text enum `DeliveryStatus` | `sending`, `sent`, `delivered`, `read`, `failed`, `received` |
| `is_read` | bool | for incoming messages: seen by the user |
| `file_name`, `file_path`, `mime_type` | text, nullable | attachments; `file_path` is absolute on this device |
| `file_size` | int, nullable | bytes |
| `transfer_state` | text enum `TransferState`, nullable | `inProgress`, `completed`, `failed`, `canceled` |
| `transfer_progress` | real, nullable | 0.0–1.0 |
| `call_duration` | text, nullable | `mm:ss` for answered calls |

Index `messages_by_peer_time` on `(peer_id, created_at)` serves the
conversation and chat-list queries.

Why `(peer_id, id)` and not just `id`: ids come from the sender, and v1 ids
were timestamps, so two peers can produce the same id. New ids are
**UUIDv7** (unique and time-ordered).

Messages are ordered by `created_at`, then by insertion order (`rowid`),
because Drift stores datetimes with one-second precision.

### Delivery today

Protocol v1 has no acknowledgements, so an outgoing message goes
`sending → sent` (or `failed`) and stops there. `delivered` and `read` are
reserved for transport v2 receipts.

## Reading: providers

From `data/providers.dart`:

| Provider | Gives |
|---|---|
| `chatListProvider` | every peer with their latest message and unread count, most recently active first (one SQL query) |
| `conversationProvider((peerId:, limit:))` | the newest `limit` messages, newest first |
| `peerProvider(id)` | one peer, or null |
| `sharedMediaProvider(peerId)` | images, videos and files with a peer |
| `callLogProvider` | call entries with their peer, newest first |
| `unreadTotalProvider` | unread incoming messages across all chats |

Chat screens load 100 messages and load 100 more each time the user scrolls
near the oldest one. The list is reversed (newest at the bottom), so new
messages appear without scrolling code.

## Writing: `ChatService`

- **Incoming events are handled one at a time, in arrival order.** A file's
  final status can arrive right after its header; the queue guarantees the
  message row exists before its status is saved. v1 could lose that status.
- **Transfer progress** is saved at most every 500 ms per transfer; final
  states are always saved. Updates only touch messages still `inProgress`,
  so a late progress event can't revive a finished transfer.
- **At startup**, transfers left `inProgress` by a previous run are marked
  `failed` (they can't resume yet; resumable transfers come with transport
  v2).
- Incoming messages are marked read immediately when their chat is open and
  the app is in the foreground. Opening a chat marks the rest read.
- Notifications for messages and incoming calls are sent only when the app
  is in the background. The service gets this state through `ChatHooks`
  callbacks, so `data/` does not depend on the UI.
- Deleting messages or clearing a chat can also delete the attached files.

## Settings (Hive)

Defined in `lib/core/storage/hive_boxes.dart`. Box `settings`
(`Box<dynamic>`):

| Key (`SettingsKeys`) | Type | Meaning |
|---|---|---|
| `userId` | String | This install's random id. Created on first launch; never changes |
| `displayName` | String | Name shown to other devices |
| `tcpPort` | int | TCP port for messaging (default 40402) |
| `themeMode` | String | `light`, `dark` or `system` |
| `notifications` | bool | Desktop settings toggle |
| `historyImported` | bool | v1 chat history has been copied into the database |

## Importing v1 history

`bootstrap()` runs `HiveImporter` (`data/legacy/hive_importer.dart`) until it
succeeds once, then sets `historyImported`.

- It reads the v1 `chat_users` box and writes everything in **one
  transaction**: if anything fails, nothing is written and it retries on the
  next start.
- Rows that already exist are skipped, so a retry never duplicates.
- The Hive files are **not deleted**; they remain as a backup.

Field mapping:

| v1 `ChatMessage` | Database |
|---|---|
| `isMe` | `outgoing` |
| `type` | `kind` (unknown values become `file`) |
| `text` | `body` |
| `timestamp` | `created_at` |
| `isRead` | `is_read` (always true for outgoing) |
| `duration` | `call_duration` |
| `status` 2 on an outgoing message | `delivery = failed` |
| other outgoing / incoming | `delivery = sent` / `received` |
| attachment `status` 1 or none | `transfer_state = completed`, progress 1.0 |
| attachment `status` 2, or 3 (cut off mid-transfer) | `failed` |
| attachment `status` 4 | `canceled` |

`ChatUser.id`, `name` and `lastSeen` become the `peers` row.

The legacy Hive models (`ChatUser` type id 0, `ChatMessage` type id 1) stay
in `data/legacy/` only for this import. Don't change them.

## Locations

### Database and settings

| Platform | Folder |
|---|---|
| Windows | `%LOCALAPPDATA%\AirChat` (kept from v1.0) |
| Android, iOS, macOS, Linux | database: the app support directory; settings: the app documents directory (`Hive.initFlutter()` default) |

### Files

From `lib/core/storage/storage_paths.dart`:

| Platform | Base folder |
|---|---|
| Android | `/storage/emulated/0/Android/media/com.airchat.app/AirChat` (app media folder; needs no permission and shows in the gallery) |
| iOS | app documents directory |
| Windows / macOS / Linux | `~/airchat` |

Inside the base folder:
- `received_files/`: incoming files. Names are sanitised and made unique,
  e.g. `photo (1).jpg`.
- `sent/`: copies of files you sent, so they stay available if the original
  moves. On Android it contains `.nomedia` so sent copies don't appear twice
  in the gallery. Voice notes are recorded here directly.

## Changing the schema

1. Edit `data/db/tables.dart`.
2. Increase `schemaVersion` in `app_database.dart` and add a step to
   `migration` that upgrades from the previous version.
3. Regenerate:
   ```sh
   dart run build_runner build --delete-conflicting-outputs
   ```
   Commit the `.g.dart` files; CI fails if they are stale.
4. Add a test that opens a database at the old version and migrates it.

## Compatibility rules

1. Enums are stored **by name**: add values, never rename them.
2. New columns must be nullable or have a default.
3. Never change the `settings` box name or an existing settings key.
4. Never delete or change the legacy Hive models while the importer exists.
5. The Windows folder must stay `%LOCALAPPDATA%\AirChat` until a migration
   moves the data.
