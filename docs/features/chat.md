# Chat

One conversation: text, images, video, voice notes, files and the call log.

## Files

| File | Role |
|---|---|
| `features/chat/chat_screen.dart` | Mobile chat screen |
| `features/chat/desktop_chat_section.dart` | Desktop chat pane (shown beside the list) |
| `features/chat/media_selection.dart` | Pick image/video/file/camera, copy to `sent/`, create the message, send |
| `features/chat/widgets/chat_screen_helpers.dart` | Message bubbles per type, progress bars, status labels |
| `features/chat/widgets/audio_recorder.dart` | Hold-to-record voice notes |

> The mobile and desktop versions duplicate a lot of logic. M3 merges them
> into one adaptive chat view.

## Sending a text

1. The message is added to the contact with `status = null` and saved.
2. `ConnectionService.sendMessage` encrypts and sends it.
3. If sending fails (for example the peer has gone), the message is marked
   `status = failed` and shows **Failed**, and a snackbar explains why.

## Sending media and files

`media_selection.dart` has one shared path for all attachment types:

1. Copy the file into `<files>/sent/` with a unique name, so files that
   share a name don't overwrite each other.
2. Add a message with `status = inProgress`, `transferProgress = 0`.
3. `ConnectionService.sendFile` queues the transfer.
4. Progress and the final status are saved by `TransferTracker`. If the send
   can't start, the message is marked failed immediately.

## Voice notes

Recorded as WAV into `sent/`. Only the microphone permission is requested.
v1.0 also asked for storage permission, which Android 13+ always denies, so
recording failed there.

## Message status labels

| `status` | Shown as |
|---|---|
| `null` or 1 | nothing (sent / received) |
| 2 | **Failed** |
| 3 | progress bar |
| 4 | **Cancelled** |

## Selection actions

Long-press selects messages: copy (single text), delete (optionally deleting
the media file too). **Forward** and **Mute notifications** are placeholders
that show "not implemented".

## Connection status

The app bar shows **Connected** when the peer has a ready, encrypted
connection (`ConnectionStateProvider.connectedPeers`), otherwise
**Not Available**. The call button is only active when connected.
