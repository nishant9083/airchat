# Chat

One conversation: text, images, video, voice notes, files and the call log.

## Files

| File | Role |
|---|---|
| `features/chat/chat_screen.dart` | Mobile chat screen |
| `features/chat/desktop_chat_section.dart` | Desktop chat pane (shown beside the list) |
| `features/chat/media_selection.dart` | Pick image/video/file/camera and hand it to `ChatService.sendAttachment` |
| `features/chat/widgets/chat_screen_helpers.dart` | Message bubbles per type, progress bars, status labels |
| `features/chat/widgets/audio_recorder.dart` | Hold-to-record voice notes |
| `features/chat/widgets/security_code_dialog.dart` | Security code (safety number), verify, accept a changed key |

> The mobile and desktop versions duplicate a lot of logic. M3 merges them
> into one adaptive chat view.

## Loading messages

The screen watches `conversationProvider` (see
[storage](../data/storage.md#reading-providers)): the newest 100 messages,
then 100 more each time the user scrolls near the oldest. The list is
reversed, newest at the bottom, so new messages show up without scrolling
code. Opening a chat marks its messages read.

## Sending while offline

The composer, attachments and voice notes work whether or not the peer is
connected. Everything goes through the **outbox**: messages are stored as
*queued* and sent, in order, as soon as the peer is reachable. The app
reconnects to the peer by itself when it shows up on the network. Details
in [storage](../data/storage.md#writing-chatservice).

## Sending a text

`ChatService.sendText`:

1. Stores the message with a new UUIDv7 id and `delivery = queued`.
2. If the peer is connected, sends it right away (`sending`, then `sent`).
3. If sending fails, the message goes back to the queue and is sent on the
   next connection.

With a 1.2 peer the status then moves to *delivered* and *read* as receipts
arrive.

## Sending media and files

`ChatService.sendAttachment` is the one path for every attachment type:

1. Copy the file into `<files>/sent/` with a unique name, so files that
   share a name don't overwrite each other.
2. Store the message as `queued` with its size and MIME type.
3. When the peer is connected, the outbox starts the transfer
   (`transfer_state = inProgress`) through `ConnectionService.sendFile`.
4. Progress and the final state are saved by `ChatService` as transfer
   events arrive. If the connection drops, the transfer is **paused** and
   stays queued. When the peer reconnects it continues where it stopped
   (with a 1.0/1.1 peer it starts over). A transfer that fails for another
   reason is marked failed; **Tap to retry** queues it again.

## Voice notes

Recorded as WAV into `sent/` and sent from there (no extra copy). Only the
microphone permission is requested. v1.0 also asked for storage permission,
which Android 13+ always denies, so recording failed there.

## Message status labels

Outgoing messages show a tick under the bubble (with a screen-reader label):

| `delivery` | Shown as |
|---|---|
| `queued` | clock + "Waiting for connection" |
| `sending` | clock |
| `sent` | ✓ |
| `delivered` | ✓✓ |
| `read` | blue ✓✓ |
| `failed` (or `transfer_state = failed`) | **Failed · Tap to retry** |

Also: `transfer_state = inProgress` shows a progress indicator,
`canceled` shows **Cancelled**, and `paused` shows **Paused at N% · resumes
when connected**, for both sent and incoming files. Otherwise incoming
messages show no status.

Incoming attachments can only be opened once completely received.

## Selection actions

Long-press (mobile) or the hover menu (desktop) selects messages: copy
(single text), delete (optionally deleting the media file too). **Clear
chat** deletes every message with the peer and keeps the peer. **Forward** and **Mute notifications** are placeholders
that show "not implemented".

## Security notices and the security code

If a known contact connects with a different identity key, or tries to
connect without one, the connection is refused and a notice appears in the
conversation (a `system` message, centred with a shield icon). See
[encryption](../security/encryption.md#trust-on-first-use).

Chat menu → **Security code** opens `showSecurityCodeDialog`:
- the 60-digit code to compare with the other person, and whether the
  contact is verified,
- **Accept new key** when a changed key is waiting (then reconnects),
- **Mark as verified** / **Mark as not verified**,
- **Forget key** (after confirming): the next key is trusted on first use.

Before the first v2 connection there is no key yet, and the dialog says so.

## Connection status

The app bar shows **Connected** when the peer has a ready, encrypted
connection (`connectionStateProvider`), otherwise
**Not Available**. The call button is only active when connected; sending
messages is not (see the outbox above). On desktop the input hint says
"Type a message (sent when connected)..." while offline.
