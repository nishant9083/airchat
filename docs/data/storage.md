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
| `data/repositories/message_repository.dart` | Messages: insert, delivery and transfer updates, receipts, the outbox, read state, delete, and the queries behind the chat list, conversations, shared media and call log |
| `data/repositories/identity_repository.dart` | Peers' identity keys: remember, pending key after a change, verified flag, forget |
| `data/db_peer_trust.dart` | `DbPeerTrust`: trust on first use for the transport, backed by `peer_identities` (see [encryption](../security/encryption.md#trust-on-first-use)) |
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
| `pinned_at` | datetime, nullable | when the chat was pinned to the top of the list; null when it isn't (schema 3). At most `ChatService.maxPinned` (3) are pinned |
| `auto_connect` | bool, default true | connect to this device by itself whenever it can be reached (schema 5); see [discovery](../transport/discovery.md#reconnecting) |

### `peer_identities`

One row per peer that has connected with protocol v2.

| Column | Type | Notes |
|---|---|---|
| `peer_id` | text, primary key | the peer's `userId` (no foreign key: a key is remembered even before the peer has a `peers` row, and survives deleting the chat) |
| `public_key` | blob | the trusted Ed25519 identity key |
| `verified` | bool | default false; set when the user confirms the security code |
| `first_seen_at` | datetime | default now |
| `pending_key` | blob, nullable | a different key the peer presented; refused until the user accepts it |

### `messages`

| Column | Type | Notes |
|---|---|---|
| `peer_id` | text → `peers.id` | **on delete cascade**: deleting a peer deletes their messages |
| `id` | text | message id; primary key is `(peer_id, id)` |
| `outgoing` | bool | sent by this device |
| `kind` | text enum `MessageKind` | `text`, `image`, `video`, `audio`, `file`, `call`, `system` (a notice from the app, e.g. "security key changed"; never sent), `sticker` (added in 2.0; stored by name, so no migration) |
| `body` | text | message text; a photo's or video's caption (empty when none); `Incoming` / `Outgoing` for calls |
| `created_at` | datetime | |
| `delivery` | text enum `DeliveryStatus` | outgoing: `queued`, `sending`, `sent`, `delivered`, `read`, `failed`; incoming: `received` |
| `is_read` | bool | for incoming messages: seen by the user |
| `file_name`, `file_path`, `mime_type` | text, nullable | attachments; `file_path` is absolute on this device |
| `file_size` | int, nullable | bytes |
| `transfer_state` | text enum `TransferState`, nullable | `inProgress`, `completed`, `failed`, `canceled`, `paused` (connection dropped; continues on reconnect) |
| `transfer_progress` | real, nullable | 0.0–1.0 |
| `call_duration` | text, nullable | For answered calls: `m:ss` or `h:mm:ss` (older rows `mm:ss`); shown in words, e.g. "1 min 5 sec" |
| `call_video` | bool, default false | a video call (schema 4); calls logged before schema 4 count as voice |
| `reply_to_id` | text, nullable | the message this one answers (schema 2) |
| `edited_at` | datetime, nullable | when the author last edited the text (schema 2) |
| `deleted_at` | datetime, nullable | deleted for everyone; the row stays as a placeholder with empty `body`, no `file_path` and no reactions (schema 2) |
| `my_reaction`, `their_reaction` | text, nullable | one emoji each (schema 2) |

Index `messages_by_peer_time` on `(peer_id, created_at)` serves the
conversation and chat-list queries.

Why `(peer_id, id)` and not just `id`: ids come from the sender, and v1 ids
were timestamps, so two peers can produce the same id. New ids are
**UUIDv7** (unique and time-ordered).

Messages are ordered by `created_at`, then by insertion order (`rowid`),
because Drift stores datetimes with one-second precision.

### `peer_addresses`

Addresses devices were reached at, for reconnecting when discovery can't
see them (schema 5). Not tied to `peers`: a device can be connected to
without being in the chat list. `PeerAddressRepository` keeps the five
most recent per device.

| Column | Type | Notes |
|---|---|---|
| `peer_id` | text | primary key with `host` and `port` |
| `host` | text | IP address |
| `port` | int | the device's TCP server port |
| `source` | text | `dialed` (this device connected there) or `incoming` (the device connected from there; with NAT, the router's address) |
| `last_success_at` | datetime | last completed handshake there |

### `pending_actions`

Reactions, edits and deletions for a peer that is not connected (schema 2).
Sent in `id` order after the peer's queued messages; see
[protocol 4.7](../transport/protocol.md#47-replies-and-message-actions).

| Column | Type | Notes |
|---|---|---|
| `id` | int, autoincrement | order |
| `peer_id` | text → `peers.id` | on delete cascade |
| `payload` | text | the action as JSON |
| `created_at` | datetime | |

### Why no `outbox` or `attachments` table

The M2 plan listed both. They turned out unnecessary:

- **Outbox:** a queued message is a `messages` row with delivery `queued`
  (or a resumable transfer state), and queued actions live in
  `pending_actions`. A separate table would duplicate those rows.
- **Attachments:** each file message has exactly one file, so its name,
  path, size, type and transfer state are columns on `messages`.

### Schema versions

| Version | Change |
|---|---|
| 1 | M2: `peers`, `peer_identities`, `messages` |
| 2 | M3: reply, edit, delete and reaction columns on `messages`; `pending_actions` |
| 3 | Pinned chats: `peers.pinned_at` |
| 4 | Video calls in the call log: `messages.call_video` |
| 5 | Reconnecting known devices: `peers.auto_connect` (existing chats on), `peer_addresses` |

### Delivery

```
queued ──▶ sending ──▶ sent ──▶ delivered ──▶ read
   ▲          │
   └──────────┘ (send failed: text goes back to the queue)
                └──▶ failed (attachment; the user can retry)
```

- Every outgoing message starts as `queued` (the **outbox**), whether or not
  the peer is online.
- `delivered` and `read` come from receipts, which only protocol v2 peers
  send. With a 1.0/1.1 peer a message stops at `sent`.
- Receipts only move the status forward, so a receipt that arrives before
  the send call returns isn't overwritten.

## Reading: providers

From `data/providers.dart`:

| Provider | Gives |
|---|---|
| `chatListProvider` | every peer with their latest message and unread count, most recently active first (one SQL query) |
| `conversationProvider((peerId:, limit:))` | the newest `limit` messages, newest first |
| `peerProvider(id)` | one peer, or null |
| `messageProvider((peerId:, id:))` | one message, or null (reply quotes) |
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
  states are always saved. Updates only touch messages still `inProgress`
  or `paused`, so a late progress event can't revive a finished transfer.
  A pause keeps the last progress. The final event of a v2 receive carries
  `filePath`, because the receiver may rename the file if the name was taken
  meanwhile.
- **Outbox.** `sendText` and `sendAttachment` store the message as
  `queued` and then *flush* the peer's outbox: if the peer is connected,
  queued messages are sent oldest first, one flush per peer at a time.
  While anything is queued, the service marks the peer *wanted*, and the
  transport connects to it as soon as it is discovered. Each new connection
  flushes again.
- **Resending.** When a v2 peer reconnects, text messages still at `sent`
  (no receipt yet) go back to the queue and are sent again. The receiver
  drops duplicates by message id but acknowledges them. v1 peers can't drop
  duplicates, so nothing is resent to them.
- **Failures.** A text that fails to send goes back to `queued` and the
  flush stops until the next connection.
- **Paused files.** If the connection drops during an upload, the transport
  throws `TransferInterrupted`. The message becomes `queued` with transfer
  state `paused`, and the flush stops. On the next connection it is sent
  again; with a v2 peer it continues from the receiver's last whole chunk
  (`startTransfer` keeps the progress). An incoming file whose connection
  drops is `paused` until the sender offers it again.
- **Failed files.** An attachment that fails for another reason (refused,
  tampered, unreadable, or a v1 transfer that broke) becomes `failed`; *Tap
  to retry* puts it back in the queue (`ChatService.retry`).
- **Receipts.** Incoming texts (and duplicates) are acknowledged with
  `delivered`, or `read` if the chat is open. A completed incoming file is
  acknowledged the same way. Opening a chat sends `read` for everything
  newly read. Notices (`system`) are never acknowledged.
- **At startup** (`recoverAfterRestart`): outgoing transfers left
  `inProgress` or `paused` by a previous run go back to `queued` as
  `paused`; incoming ones become `paused`; texts left `sending` go back to
  `queued`.
- Incoming messages are marked read immediately when their chat is open and
  the app is in the foreground. Opening a chat marks the rest read.
- Notifications for messages and incoming calls are sent only when the app
  is in the background. The service gets this state through `ChatHooks`
  callbacks, so `data/` does not depend on the UI.
- Deleting messages or clearing a chat can also delete the attached files.
- **Actions** (`react`, `editMessage`, `deleteForEveryone`) change the row
  here first, then are sent right away to a connected v2 peer, or kept in
  `pending_actions` and sent after the queued messages when it reconnects
  (dropped for a v1 peer). Incoming actions are applied only to messages
  the sender wrote (edit, delete) or that exist (reaction). `forward`
  re-sends copies through the normal outbox.

## Settings (Hive)

Defined in `lib/core/storage/hive_boxes.dart`. Box `settings`
(`Box<dynamic>`):

| Key (`SettingsKeys`) | Type | Meaning |
|---|---|---|
| `userId` | String | This install's random id. Created on first launch; never changes |
| `displayName` | String | Name shown to other devices |
| `tcpPort` | int | TCP port for messaging (default 40402) |
| `themeMode` | String | `light`, `dark` or `system` |
| `useSystemColors` | bool | Use the platform accent colour (default false) |
| `messageNotifications` | bool | Notify about new messages while in the background (default true) |
| `notifications` | bool | Desktop settings toggle |
| `closeToTray` | bool | Desktop: closing the window hides to the tray (default true) |
| `systemCallScreen` | bool | Phones: ring with the system call screen (default true) |
| `stayReachable` | bool | Android: foreground service in the background (default true) |
| `showMediaInGallery` | bool | Phones: received photos and videos show in Gallery (Android) or are saved to Photos (iPhone) (default true); see [media folders](#media-folders) |
| `reactionCounts` | Map | Emoji to how often this user reacted with it; orders the quick-reaction bar |
| `lastSeenVersion` | String | Version whose "what's new" was shown, or that was installed fresh. Missing on 1.x installs, so updating from 1.x shows the notes |
| `historyImported` | bool | v1 chat history has been copied into the database |
| `identitySeed` | String | Only in builds before the keystore, or where no keystore works: base64 of this install's 32-byte Ed25519 seed. Moved to the platform keystore on start; see [encryption](../security/encryption.md#identity-keys). **Secret** |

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

From `lib/core/storage/storage_paths.dart` (`getAirChatFilesDir`):

| Platform | Base folder |
|---|---|
| Android | `/storage/emulated/0/Android/media/com.airchat.app/AirChat` (the app's media folder on shared storage: no permission needed, indexed by the gallery, reachable with a file manager) |
| iOS | app Documents folder, shown in the Files app (*On My iPhone → AirChat*; `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`) |
| Windows / macOS / Linux | `~/airchat` |

#### Media folders

Inside the base folder, media is sorted by kind like other messengers do
(`lib/core/storage/media_folders.dart`):

```text
Media/
  AirChat Images/            received photos and GIFs
  AirChat Images/Sent/       copies of photos you sent
  AirChat Video/ (+ Sent/)
  AirChat Audio/ (+ Sent/)
  AirChat Voice Notes/ (+ Sent/)
  AirChat Documents/ (+ Sent/)
  AirChat Stickers/ (+ Sent/)
```

- **Received** files go in the folder for the kind the sender announced
  (`fileType`: `image`, `video`, `audio`, `sticker`; anything else is a
  document). Audio named like a voice note (`Voice note <date time>.wav`,
  or 1.x's `audio_<ms>.wav`) goes with voice notes. Names are sanitised and
  made unique, e.g. `photo (1).jpg`, so a sender can't write outside the
  folder.
- **Sent** copies go in the kind's `Sent/` folder, so they stay available if
  the original moves and files that share a name don't overwrite each
  other. Voice notes are recorded straight into `AirChat Voice Notes/Sent/`.
- **Gallery** (`lib/core/storage/media_library.dart`, created and checked
  at every start):
  - Android: `Sent/` folders, stickers and voice notes always contain
    `.nomedia`, so your own photos don't show twice and voice notes stay out
    of music players. `AirChat Images` and `AirChat Video` are visible, and
    each received photo or video is handed to the media scanner
    (`airchat/media` channel, `MediaScannerConnection.scanFile`) so it shows
    in Gallery at once. With **Show media in the gallery** off, those two
    folders get `.nomedia` too, so nothing new shows from then on; what the
    gallery already shows stays (gallery apps such as MIUI Gallery keep
    their own list and only drop deleted photos, and AirChat doesn't fake
    deletions to force it). Turning it back on removes `.nomedia` and scans
    every photo and video in the two folders, so all of them show again. Audio and documents are left to the
    system's own scan.
  - iPhone: received photos and videos are saved to the **AirChat** album in
    Photos (`gal`; asks once for permission to add). Turning the setting off
    stops new ones; what's in Photos stays.
  - Desktop: just folders.
- Files from before 2.0 stay where they were (`received_files/`, `sent/`);
  their messages keep working.
- `.partial/`: unfinished v2 downloads (`<key>.part` plus a `<key>.json`
  sidecar) and small "done" markers, so transfers resume after a dropped
  connection or a restart. Entries untouched for 7 days are deleted at
  startup. See [protocol 4.6](../transport/protocol.md#46-file-transfer-v2).

## Changing the schema

1. Edit `data/db/tables.dart`.
2. Increase `schemaVersion` in `app_database.dart` and add a step to
   `migration` that upgrades from the previous version.
3. Regenerate:
   ```sh
   dart run build_runner build --delete-conflicting-outputs
   ```
   Commit the `.g.dart` files; CI fails if they are stale.
4. Add a test that opens a database at the old version and migrates it
   (see `test/data/migration_test.dart`).

## Compatibility rules

1. Enums are stored **by name**: add values, never rename them.
2. New columns must be nullable or have a default.
3. Never change the `settings` box name or an existing settings key.
4. Never delete or change the legacy Hive models while the importer exists.
5. The Windows folder must stay `%LOCALAPPDATA%\AirChat` until a migration
   moves the data.
