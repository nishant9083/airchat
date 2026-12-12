# Storage

AirChat keeps everything on the device: chat history in Hive (via the
maintained `hive_ce` fork) and sent/received files in a folder.

> M2 replaces Hive with an SQLite database (Drift) with separate message
> rows, indexes, paging and search. Until then, follow the compatibility
> rules below.

## Hive boxes

Defined in `lib/core/storage/hive_boxes.dart`.

| Box | Type | Contents |
|---|---|---|
| `settings` | `Box<dynamic>` | key/value settings, see below |
| `chat_users` | `Box<ChatUser>` | one entry per contact, keyed by their `userId` |

### Settings keys (`SettingsKeys`)

| Key | Type | Meaning |
|---|---|---|
| `userId` | String | This install's random id. Created on first launch; never changes |
| `displayName` | String | Name shown to other devices |
| `tcpPort` | int | TCP port for messaging (default 40402) |
| `themeMode` | String | `light`, `dark` or `system` |
| `notifications` | bool | Desktop settings toggle |

## Models

Field numbers are the on-disk format: **never reuse or renumber them.**
Add new fields with new numbers.

### `ChatUser`: type id 0

| # | Field | Type |
|---|---|---|
| 0 | `id` | String (peer `userId`) |
| 1 | `name` | String |
| 2 | `lastSeen` | DateTime |
| 4 | `messages` | List&lt;ChatMessage&gt; |

(Field 3 is not used. Leave it unused: data written by an earlier build may
contain it.)

### `ChatMessage`: type id 1

| # | Field | Type | Notes |
|---|---|---|---|
| 0 | `senderId` | String | `'me'` for own messages |
| 1 | `text` | String | message text, or `Incoming`/`Outgoing` for calls |
| 2 | `timestamp` | DateTime | |
| 3 | `isMe` | bool | |
| 4 | `isRead` | bool | |
| 5 | `type` | String | `text`, `image`, `video`, `audio`, `file`, `call` |
| 6 | `fileName` | String? | |
| 7 | `filePath` | String? | absolute path on this device |
| 8 | `mimeType` | String? | |
| 9 | `id` | String | message id (ISO-8601 time today) |
| 10 | `transferProgress` | double? | 0.0–1.0 while transferring |
| 11 | `status` | int? | `TransferStatus`: 1 success, 2 failed, 3 in progress, 4 cancelled |
| 12 | `duration` | String? | call length `mm:ss` |

### Regenerating adapters

After changing a model:
```sh
dart run build_runner build --delete-conflicting-outputs
```
This updates `*.g.dart` and `lib/hive_registrar.g.dart`. Commit them; CI fails
if they are stale.

### Known limitation

All of a contact's messages are stored inside the `ChatUser` record, so
every `save()` rewrites the whole conversation. This is why writes are kept
to a minimum (see below) and why M2 moves to a real database.

## Database location

| Platform | Folder |
|---|---|
| Windows | `%LOCALAPPDATA%\AirChat` (kept from v1.0) |
| Android, iOS, macOS, Linux | the app documents directory (`Hive.initFlutter()` default) |

## File locations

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
  in the gallery.

## Transfer progress

`lib/data/transfer_tracker.dart` is the only place that saves file-transfer
progress. It starts in `bootstrap()` and listens for the whole app lifetime.

- In-progress updates are saved **at most every 500 ms per message**, so a
  large file causes a few dozen writes instead of one per 64 KiB chunk.
- Success and failure are always saved immediately.
- It works whether or not the chat is open. In v1.0, progress was saved
  only while the chat screen was open, so closing it during a transfer left
  the message "in progress" forever.

## Compatibility rules

1. Never rename a box or change a type id or field number.
2. New fields must be nullable or have a default, because old records don't
   have them.
3. `TransferStatus` numbers are stored; don't change them.
4. The Windows path must stay `%LOCALAPPDATA%\AirChat` until a migration
   moves the data.
