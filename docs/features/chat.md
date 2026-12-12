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

> The mobile and desktop versions duplicate a lot of logic. M3 merges them
> into one adaptive chat view.

## Loading messages

The screen watches `conversationProvider` (see
[storage](../data/storage.md#reading-providers)): the newest 100 messages,
then 100 more each time the user scrolls near the oldest. The list is
reversed, newest at the bottom, so new messages show up without scrolling
code. Opening a chat marks its messages read.

## Sending a text

`ChatService.sendText`:

1. Stores the message with a new UUIDv7 id and `delivery = sending`.
2. `ConnectionService.sendMessage` encrypts and sends it.
3. Marks it `sent`, or `failed` if sending throws (for example the peer has
   gone). Failed messages show **Failed** and a snackbar explains why.

## Sending media and files

`ChatService.sendAttachment` is the one path for every attachment type:

1. Copy the file into `<files>/sent/` with a unique name, so files that
   share a name don't overwrite each other.
2. Store the message with `transfer_state = inProgress`, progress 0, size
   and MIME type.
3. `ConnectionService.sendFile` queues the transfer.
4. Progress and the final state are saved by `ChatService` as transfer
   events arrive. If the send can't start, the message is marked failed
   immediately.

## Voice notes

Recorded as WAV into `sent/` and sent from there (no extra copy). Only the
microphone permission is requested. v1.0 also asked for storage permission,
which Android 13+ always denies, so recording failed there.

## Message status labels

| State | Shown as |
|---|---|
| sent, received, completed | nothing |
| `delivery = failed` or `transfer_state = failed` | **Failed** |
| `transfer_state = inProgress` | progress indicator |
| `transfer_state = canceled` | **Cancelled** |

Incoming attachments can only be opened once completely received.

## Selection actions

Long-press (mobile) or the hover menu (desktop) selects messages: copy
(single text), delete (optionally deleting the media file too). **Clear
chat** deletes every message with the peer and keeps the peer. **Forward** and **Mute notifications** are placeholders
that show "not implemented".

## Connection status

The app bar shows **Connected** when the peer has a ready, encrypted
connection (`connectionStateProvider`), otherwise
**Not Available**. The call button is only active when connected.
