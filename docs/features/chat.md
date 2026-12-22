# Chat

One conversation: text, images, video, voice notes, files and the call log.

## Files

| File | Role |
|---|---|
| `features/chat/chat_view.dart` | The conversation: header, messages, selection, composer. Used as a page and as the home screen's detail pane |
| `features/chat/chat_screen.dart` | `ChatView` as a page (`/chat/<peerId>`) |
| `features/chat/open_attachment.dart` | Opens images and videos in the viewer, other files in the system app |
| `features/chat/media_selection.dart` | Pickers (gallery, camera, files; several at once) returning paths, and `sendFiles` |
| `features/chat/albums.dart` | Groups photos and videos sent together into albums (`groupIntoEntries`, `albumRows`) |
| `features/chat/widgets/album_bubble.dart` | An album: the 2x2 grid and its "+N" tile, each tile's transfer state (`AlbumTile`), the album's status line |
| `features/chat/album_page.dart` | The whole album as a full-width list, opened from "+N" (`showAlbum`) |
| `features/chat/widgets/attachment_sheet.dart` | The attach sheet (tabs Gallery, Files, Audio, Recent, Clipboard; picking and the send bar) |
| `features/chat/widgets/device_gallery.dart` | The phone's photos and videos in the sheet's Gallery: access, limited access, paging; the pickable tile and its order badge |
| `features/chat/camera/camera_page.dart` | The camera: tap for a photo, hold for a video |
| `features/chat/widgets/media_send_preview.dart` | Full-screen preview of photos and videos before sending: remove, add more, edit photos, send |
| `features/chat/media_editor/` | The photo editor: crop, turn, draw and write on a photo before sending ([photo editor](photo-editor.md)) |
| `features/chat/widgets/composer_button.dart` | The 48 px round send/save/record button |
| `features/chat/widgets/message_bubble.dart` | Bubbles for every message type, the status line, day separators, system notices |
| `features/chat/widgets/bubble_shape.dart` | The bubble outline (grouped corners, tail) and which messages group (`sameBubbleGroup`) |
| `features/chat/widgets/bubble_meta.dart` | The time, *edited* and tick inside a bubble, on a photo, or under a sticker |
| `features/chat/widgets/composer.dart` | The field (emoji, text, attach, camera) and the send or record button |
| `features/chat/widgets/contact_info.dart` | Contact details, security code, shared media and files |
| `features/chat/widgets/chat_dialogs.dart` | Confirmations for deleting messages and clearing or deleting a chat |
| `features/chat/widgets/audio_recorder.dart` | Voice notes: `VoiceRecorder` and its backend; the recording bar is in `composer.dart` |
| `features/chat/widgets/security_code_dialog.dart` | Security code (safety number), verify, accept a changed key |

The same `ChatView` is used everywhere; only where it sits changes with the
window size (see [home](home.md#layout)).

## Header

Avatar with presence dot, name, and status: **Connected**, **On this
network**, or *Last seen …* when offline. While the other person types it
shows **typing…** (v2 devices; see
[protocol 4.7](../transport/protocol.md#47-replies-and-message-actions)).
The composer sends this device's typing state the same way
(`features/chat/typing.dart`); editing an old message doesn't count. Tapping the name shows
[contact info](#contact-info). The video and voice call buttons start a
call; when the peer isn't connected they say so instead. The ⋮ menu holds
**Contact info**, **Search**, **Media and files**, **Security code** and
**Clear chat**. There is no info button and no side drawer to swipe in:
the header and the menu are the two ways in.

### Calls in the chat

Each call shows as an entry like WhatsApp's: its type (**Voice call** /
**Video call**, or **Missed voice call** / **Missed video call** in red when
one came in unanswered), a direction arrow, and the length or *No answer* /
*Missed*. Tapping it calls back the same way, voice or video
(`features/calls/call_log_text.dart` holds the wording the chat, the chat
list and the Calls tab share). Long-press selects it like any message; it
can be deleted but not replied to, forwarded or reacted to.

## Bubbles

**Time and ticks sit inside the bubble** (`BubbleMeta`), like WhatsApp
and Telegram: in the bottom-right corner, beside the end of the last line
of text and a few pixels below it (`_metaDrop`), when it fits; on a line
of their own at the bottom right when it doesn't. The bubble measures its
text to decide (`_TextWithMeta`), so no invisible characters are added to
the text that copy or screen readers would pick up.

| Message | Where the time goes |
|---|---|
| Text, caption, deleted | End of the last line |
| Photo or video without a caption, album | On the picture, white on a dark pill |
| File, voice note, call, sticker in a reply | Bottom right, under the content |
| Big emoji, sticker | Under it, on a small pill (there is no bubble) |

Edited messages show *edited 2:05 PM*. The line **under** a bubble only
appears when something needs saying: "Waiting for connection", "Failed ·
Tap to retry", transfer progress, *Paused* or *Cancelled*
(`MessageStatusLine(timeInBubble: true)`).

**Arriving messages** slide in at the bottom; ticks pop in as they
change; the header shows animated dots while the other side types. See
[motion](../architecture/design-system.md#spacing-shape-and-motion).

**Background.** Every chat shows the background chosen in *Settings →
Appearance*: doodles (default), plain, a soft colour or a photo. See
[design system](../architecture/design-system.md#chat-background).

**Grouping.** Messages from the same side, on the same day, at most five
minutes apart (`bubbleGroupGap`) form a group. Inside a group the bubbles
sit 2 px apart (8 px before a new group), the corners where they meet are
tightened, and only the last one has a **tail**: a small hook at its
bottom corner, drawn by `BubbleShape` just outside the bubble. Albums
group like any other message; app notices never do.

## Loading messages

The screen watches `conversationProvider` (see
[storage](../data/storage.md#reading-providers)): the newest 100 messages,
then 100 more each time the user scrolls near the oldest. The list is
reversed, newest at the bottom, so new messages show up without scrolling
code. Messages from different days are separated by a label (*Today*,
*Yesterday*, the weekday, or the date). Opening a chat marks its messages
read; an empty chat says hello and that messages stay on the local network.

## Composer

One row: a rounded field holding the emoji button, the text, attach and,
on phones, a camera button while the field is empty; then one round
button that records a voice note when the field is empty and sends
otherwise. Everything is one height: the one-line field, its icons and
the button are all 48 px (`ComposerButton.size`), on desktop too, where
Flutter otherwise makes buttons 40. Text and hint are 16 px (`bodyLarge`,
line height 24, 12 above and below). The field grows to six lines; its
icons and the button stay at the bottom. On desktop **Enter** sends and
**Shift+Enter** starts a new line; on phones the keyboard's return key adds
a line. While a voice note is recorded the field gives way to the
recording (see [Voice notes](#voice-notes)).

**Emoji panel.** The emoji button opens the full picker under the field:
categories, search, recently used and skin tones (long-press an emoji; the
last tone is remembered). Picked emoji go in at the cursor and the panel's
backspace deletes. On phones the panel takes the keyboard's place: the
button turns into a keyboard button, and tapping the field or **Back**
brings the keyboard back. On desktop it opens beside the keyboard and
**Esc** closes it. The picker is `emoji_picker_flutter`, themed in
`shared/emoji/emoji_panel.dart`; recently used emoji are kept in its own
preferences.

Emoji are drawn with the **system emoji font** (Apple's on iPhone and Mac,
Google's on Android, Microsoft's on Windows, usually Noto on Linux), so
they look native everywhere and cost no download. On Android the picker
hides emoji the phone's font can't draw yet.

**GIFs and stickers from the keyboard.** On Android, the keyboard's GIF
and sticker buttons (Gboard, Samsung Keyboard) work in the message field:
the chosen GIF or sticker is sent at once. A GIF is sent as a photo that
plays; a PNG or WebP (what keyboards use for stickers) is sent as a
**sticker**; a JPEG as a photo. The keyboard does the online search; AirChat only receives the file,
so it stays offline. There's no GIF search inside AirChat on purpose: it
would need internet and send search words to Tenor or Giphy. On iPhone,
GIF keyboards copy the GIF instead; send it from Photos or Files. On
desktop, drag, paste or attach GIF files.

GIFs are sent as photos and play in the chat and in the viewer, with a
**GIF** badge in the corner; previews and quotes say "GIF"
(`isGif` in `widgets/message_bubble.dart`).

**Stickers** are shown like big emoji: the picture alone at 160 px, no
bubble or frame, transparent parts showing the chat behind; animated WebP
stickers play. Tapping one does nothing more (long-press works as for any
message). Previews and quotes say "Sticker"; they are left out of the
chat's media gallery and the photo viewer. A sticker sent to an AirChat
1.0/1.1 device arrives there as a photo.

**Big emoji.** A text message of only one to three emoji (spaces between
them allowed) is shown large without a bubble, smaller the more there
are. Not for replies, which need the bubble for the quote. Which messages
qualify is decided by `shared/emoji/emoji_text.dart` (flags, keycaps,
skin tones and family sequences count as one emoji; plain ©, ™ and digits
don't).

## Attachments

The attach button opens the **attach sheet** (`attachment_sheet.dart`). On
phones it is a bottom sheet that opens at about two-thirds height and can be
dragged up to full height or down to close (or tap outside it). On desktop
it is a panel (440 × 560 at most) just above the attach button, without a
drag handle; Esc or a click outside closes it (`showAnchoredPanel`, see
[design system](../architecture/design-system.md#sheets-panels-and-dialogs)).
Tabs along the bottom switch what it shows:

| Tab | What it shows |
|---|---|
| **Gallery** | A **Camera** tile (phones), an **All photos** tile that opens the system photo picker (a file dialog on desktop), then, three to a row: on phones the phone's own photos and videos, newest first (`device_gallery.dart`); on desktop the photos and videos already shared in AirChat |
| **Files** | **Browse files on this device** (any files, several at once, confirmed with their sizes), then documents shared in AirChat |
| **Audio** | **Browse audio files**, then audio shared in AirChat |
| **Recent** | Everything sent or received in any chat, newest first, with whom ("Sent to Bob", "From Alice") and when |
| **Clipboard** | Copied text, and on desktop and iPhone copied files or an image. Read only when the tab is opened, since Android tells the user each time an app reads the clipboard |

**The phone's gallery** (`photo_manager`) asks for access the first time
the sheet opens. With access refused, a banner says why with **Allow** (the
prompt again, or the app's settings once the system stops showing it), and
the tab shows what was shared in AirChat instead. With only some photos
allowed (Android 14+, iPhone), a banner offers **Manage** to change which.
Photos load 60 at a time as you scroll, and the grid follows changes to the
library (a new photo, access changed in Settings). A picked photo's file is
looked up when it's picked, and sent as it is.

"Shared in AirChat" is `MessageRepository.watchSharedFiles`: attachments
sent from this device, and received ones that arrived completely, not
deleted, whose file is still on disk. A file shared in several chats shows
once.

**Picking in the sheet.** Tap items to pick them, in any tab; a number
shows the order they will be sent in, and a picked photo shrinks a little.
Picks are kept across tabs, and each tab shows how many of its items are
picked. A **send bar** slides up with the count, the total size and an
**Original quality** tag (AirChat sends files as they are), a caption
field and Send. Picked items go out in order, each as its own message;
copied text is sent as a text message, and a copied image is saved as a PNG
first.

When photos or videos are picked, Send becomes **Next**: the full-screen
preview opens over the sheet with every file picked, for captions and the
[photo editor](photo-editor.md). Other files picked with them (documents,
audio) show there too, as an icon with their name, type and size. Only
copied text stays out. Its Send sends everything: the files as they came
back from the preview (some may have been removed, added or edited) take
the place of the first one picked; copied text keeps its place. Back from the preview
returns to the sheet with the picks kept. If only photos and videos are
picked, a caption typed in the sheet moves onto the first of them in the
preview. With files or text picked too, it's sent as a text message.
Without photos or videos, Send sends straight from the sheet, the caption
as a text message.

The system pickers and the camera:

| From | What it does |
|---|---|
| **All photos** | Photos and videos together, **several at once**. Then the preview |
| **Camera** (phones) | AirChat's camera (`camera/camera_page.dart`): **tap** the shutter for a photo, **hold** it to record a video and let go to stop. Then the preview. The camera button in the field opens the same camera |
| **Browse files** | Any files, several at once, listed with their sizes to confirm |
| **Browse audio** | Audio files, several at once, confirmed the same way |

**The camera** opens on the back camera, full screen on black, with the
preview's own shape. Top: close, the recording time (red, while
recording) and the flash (off, auto, on; on also lights the torch while
recording). Bottom: "Tap for a photo, hold for a video", the shutter
(white; larger and red while recording) and switch camera. A hold let go
within 0.6 s counts as a tap. Without microphone access videos are
recorded without sound; without camera access it says so with **Open
settings**. The camera is released while the app is in the background.

**Preview before sending** (`media_send_preview.dart`): photos and videos
show full screen on black, "Send to Bob" and "2 of 5" on top. Swipe
between them or tap a thumbnail; pinch to zoom a photo. **Remove** takes
the current one out (removing the last one cancels); **Add more** (the +
after the thumbnails) opens the gallery again and appends what wasn't
picked yet. A file that isn't a photo or video shows as its icon with its
name, type and size ("PDF · 2.0 MB"); files have no caption (captions
show only under photos and videos), so the field gives way to "Files are
sent without a caption". **Edit** (photos only, not GIFs or videos) opens the
[photo editor](photo-editor.md); the edited photo replaces the original
and keeps its caption. The send button shows the count. Videos show their
first frame; they aren't played here.

### Captions

Under the preview, **Add a caption…** gives the current photo or video a
caption; each item keeps its own (swipe to another and the field shows
that one's). Captions are trimmed and kept to 1,024 characters
(`maxCaptionLength`, `cleanCaption` in `chat_service.dart`); an empty one
means none. The caption is the message's `body`, so it shows:

- **in the chat** under the picture, in the same bubble;
- **in the viewer** at the bottom (above a video's controls), hidden with
  the top bar when you tap;
- **in the chat list and reply quotes** instead of "Photo" / "Video";
- **in search**, which looks through captions as well as text.

A captioned photo or video stands on its own instead of joining an album,
like WhatsApp. Captions travel in the file offer (`caption`, see
[protocol 4.6](../transport/protocol.md#46-file-transfer-v2)), so 1.x
devices get the photo without it. Documents, audio, drag and drop and paste
send without captions.

Files go out in the order shown, each as its own message through
`ChatService.sendAttachment` (so each has its own progress, retry and
cancel), and photos and videos show as an **album**. If the platform
can't give a path for a picked file (some cloud providers), it's left out
and a message says how many. A refused camera or gallery permission shows
"Could not take a photo" (or similar) instead of failing silently.

Drag and drop and paste on desktop still ask first with the file list
([below](#drag-and-drop-paste-desktop)).

## Albums

Photos and videos sent together show as one grid in one bubble, like
WhatsApp and Telegram (`albums.dart`, `widgets/album_bubble.dart`).
Nothing extra is sent or stored: albums are found when the list is drawn,
so they work with every version, 1.x devices included. Messages form an
album when they are, in a row:

- photos or videos (GIFs included; not stickers, files or voice notes),
- from the same side, not replies, not deleted and without a
  [caption](#captions),
- each at most **2 minutes** after the one before (on the receiving side
  each arrives after the one before it finished, so the gap allows for
  transfers), and on the same day.

Two or more make an album, with no upper limit: 50 photos sent together
are one bubble, like WhatsApp (`albumGridMax`). The grid by count (rows
top to bottom):

| Count | Rows |
|---|---|
| 2 | 2 |
| 3 | 1, 2 |
| 4 or more | 2, 2 |

A row of one is a banner (60% as high as wide); others are squares. The
grid is 300 wide at most (80% of the chat on narrow screens).

**"+N"**: with five or more, the fourth tile is its photo dimmed under
**+N**, the number of items the grid doesn't show (the covered fourth
included, so 12 photos show three tiles and "+9"; `AlbumEntry.hidden`).
While any hidden item transfers, a ring around the count shows their
combined progress; a failed one adds an error icon in its corner. Tapping
"+N" opens the [album page](#album-page); long-pressing it, or tapping it
while selecting, selects all the hidden items at once (again: unselects
them). Jumping to a hidden item (search, a quote) highlights "+N".

**Each tile is still its own message.** Tapping opens it in the viewer
(swipe on to the others); long-press selects it or brings up the reaction
bar for it; in selection mode taps add tiles one by one. Swiping the album
replies to its newest photo. Reactions to the tiles you can see show
under the album one by one; reactions to hidden items share one summary
chip (their emoji and how many have any) that opens the album page. Each tile
shows its own state: a progress ring while it transfers, pause, cancelled
or failed icons, a play button on videos.

**Time and ticks** sit on the grid's bottom corner: the newest one's time
and the ticks of the one least far along, so the album reads ✓✓ once
every photo was delivered (`albumMetaMessage`).

**Status line** under the album: "Sending 2 of 5" (or "Receiving…", or
"Paused · … · resumes when connected") while any are unfinished, with
**Cancel the rest**; "Failed · Tap to retry" if any failed or were
cancelled (retry sends all of those again); otherwise nothing.

### Album page

Tapping "+N" shows every item of the album one under the other, full
width at its own shape (videos and pictures still on their way as 4:3
boxes), like WhatsApp (`album_page.dart`). A page on phones; on desktop a
dialog up to 640 wide with a close button. The title is the sender
(*You* for your own) over "9 photos, 3 videos · Today, 3:42 PM".

Each item has its time and ticks in the corner, its transfer state, its
own status line (progress, retry, cancel) and its reactions (tap a chip
like in the chat). Tapping opens the viewer, swiping through the album;
long-press selects, with **Reply** and **React** for one, **Forward** and
**Delete** for any. Reply goes back to the chat with the quote in the
composer.

The page follows the album live from the chat's own loaded messages
(`conversationProvider` with the chat's limit): transfers, reactions,
deletions and photos still arriving show up, and it closes once nothing
is left.

## Sending while offline

The composer, attachments and voice notes work whether or not the peer is
connected. Everything goes through the **outbox**: messages are stored as
*queued* and sent, in order, as soon as the peer is reachable. The app
reconnects to the peer by itself when it shows up on the network. Details
in [storage](../data/storage.md#writing-chatservice).

## Formatting

Messages and captions support WhatsApp's formatting
(`shared/format/message_format.dart`):

| Type | Shows |
|---|---|
| `*bold*` | **bold** |
| `_italic_` | *italic* |
| `~strike~` | ~~strikethrough~~ |
| `` `code` `` | inline monospace |
| ```` ```block``` ```` | monospace, may span lines; nothing inside is formatted |
| `- item` or `* item` at a line start | • item |
| `> text` at a line start | a quote bar before the line |

A marker counts only at a word boundary, as in WhatsApp: it opens after a
space, punctuation or the start and before a non-space, and closes after a
non-space and before a space, punctuation or the end, on the same line.
So `snake_case_names`, `2*3*4` and `* not this *` stay as typed. Bold,
italic and strikethrough nest (`*_both_*`).

**Typing:** the message field (and the caption field in the send preview)
shows the formatting live, with the markers faded. Select text for
**Bold**, **Italic**, **Strikethrough** and **Monospace** in the selection
menu; on desktop also Ctrl/⌘+B, +I, +Shift+X and +Shift+M. Choosing one
again on the same selection takes the markers away, and spaces at the ends
of a selection stay outside them.

**Showing:** bubbles hide the markers. One-line places (the chat list,
reply quotes, notifications, search results) show the text without
markers. Copy and edit keep the markers, so the text round-trips. The text
is sent exactly as typed, so 1.x devices show the markers.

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

1. Copy the file into its kind's `Sent/` folder (e.g.
   `Media/AirChat Images/Sent/`) with a unique name, so files that share a
   name don't overwrite each other. See
   [media folders](../data/storage.md#media-folders).
2. Store the message as `queued` with its size and MIME type.
3. When the peer is connected, the outbox starts the transfer
   (`transfer_state = inProgress`) through `ConnectionService.sendFile`.
4. Progress and the final state are saved by `ChatService` as transfer
   events arrive. If the connection drops, the transfer is **paused** and
   stays queued. When the peer reconnects it continues where it stopped
   (with a 1.0/1.1 peer it starts over). A transfer that fails for another
   reason is marked failed; **Tap to retry** queues it again.

## Voice notes

Tap the microphone to record. The recording shows right in the composer,
in the field's place: **Discard**, a dot (red and pulsing while recording,
grey when paused), the running time and *Recording* or *Paused*, and
**Pause**/**Resume**; the round button becomes **Send voice note**. On
desktop **Esc** discards and **Enter** sends. Back on a phone, or leaving
the chat, throws the recording away. `VoiceRecorder` (`audio_recorder.dart`)
does the recording, through `VoiceRecorderBackend` (the `record` plugin,
or a fake in tests). Recorded as WAV into `sent/` and sent from there (no
extra copy). Only the microphone permission is
requested, the first time you record. v1.0 also asked for storage permission,
which Android 13+ always denies, so recording failed there.

## Message status labels

Outgoing messages show a tick next to the time inside the bubble (with a
screen-reader label); problems are also spelled out under the bubble:

| `delivery` | Shown as |
|---|---|
| `queued` | clock, and "Waiting for connection" under the bubble |
| `sending` | clock |
| `sent` | ✓ |
| `delivered` | ✓✓ |
| `read` | blue ✓✓ (light cyan inside a sent bubble) |
| `failed` (or `transfer_state = failed`) | ⓘ, and **Failed · Tap to retry** under the bubble |

Also: `transfer_state = inProgress` shows a progress indicator,
`canceled` shows **Cancelled**, and `paused` shows **Paused at N% · resumes
when connected**, for both sent and incoming files. Otherwise incoming
messages show no status.

Incoming attachments can only be opened once completely received.

## Opening attachments

Tapping a photo or video opens the full-screen viewer
(`shared/media/viewer/`); other files open in the system's default app.
Attachments open only once completely received.

The viewer shows the chat's photos and videos together, oldest first:

| Gesture or key | What it does |
|---|---|
| Swipe sideways, ←/→, Page Up/Down | Previous or next photo or video |
| Drag down or up | The photo follows the finger and shrinks, the chat shows through; let go past ~110 px (or flick) to close, or it springs back |
| Tap a photo | Hides or shows the top bar (sender, date and time, "3 of 12", *Open with another app*) |
| Double-tap a photo | Zooms to 2.5x at that point, animated; again to zoom out. Pinch zooms up to 6x: as soon as a second finger touches, paging is off for that touch, so a pinch that drifts sideways still zooms. While zoomed, swiping and dragging pan the photo instead |
| Tap a video | Shows or hides its controls and the top bar |
| Double-tap a video's left or right side | Skips back or forward 10 s |
| Hold on a video | Plays at 2x while held |
| Space | Plays or pauses a video |
| Full screen button (video) | Phones: landscape for a landscape video, system bars hidden. Desktop: the window goes full screen. Undone when you leave the video |
| Esc, back | Close |

What makes it quick:

- **The photo grows out of its bubble** and flies back on close (a Hero
  shared by the bubble and the viewer page, `mediaHeroTag`). Only chat
  bubbles have one: the gallery and contact info open with a fade, since
  on desktop contact info sits in the chat's own screen and two Heroes
  with one tag would clash.
- **Photos show at once.** The bubble decodes its photo 720 px wide; the
  viewer shows that same copy (straight from the image cache) and swaps in
  one sized for the screen (2x its pixels, at most 4096) when decoded. The
  next and previous photos are decoded ahead.
- **Videos get a player only while on screen.** A video page shows its
  still, makes one player when it becomes the current page, plays at
  once, and pauses when you swipe on; the player goes with the page. A
  video that can't be played says so instead.
- **Our own video controls**, not media_kit's: theirs claim every
  horizontal and vertical drag over the whole video, even with their swipe
  gestures turned off, so you could neither swipe to the next item nor drag
  to close from a video. Ours take no drags; only the seek slider takes a
  sideways drag. Play/pause in the middle; time, slider, length and mute
  at the bottom.
- **Video thumbnails are still images.** Bubbles and the gallery used to
  run a live player each; now `VideoThumbnails` makes a still once (one
  hidden player, one video at a time), saves it with the video's length
  in the app's cache, and every bubble shows that with a length badge.
  On Android the still comes from the system's `MediaMetadataRetriever`
  (a channel in `MainActivity.kt`), a frame a tenth of the way in (at most
  1 s): a hidden media_kit player never gets its video output there, which
  waits for a `Video` widget on screen, so opening a file in one waited
  forever. Desktop and Apple use a hidden media_kit player (software
  decoding, then a screenshot), each try limited to 15 s so one bad file
  can't hold up the rest.
- The route is see-through and fades, so the chat stays visible behind a
  drag.

## Message actions

Long-press a message (or right-click it on desktop) to select it; while
selecting, taps add or remove messages and **Back** or the close button
ends selection. Selecting works anywhere across the message's row, but
opening it (a photo, a file, calling back) answers only taps on the bubble
itself: the empty space beside it does nothing. The app bar then offers:

| Action | When | What it does |
|---|---|---|
| **Reply** | one message | Shows "Replying to …" above the field; the sent text carries a quote of the original. Tapping a quote jumps to the original, loading older messages if needed |
| **React** | one message | Opens the full emoji picker (a bottom sheet on phones, a panel beside the button on desktop); any emoji can be a reaction. Picking your current one again removes it |
| **Edit** | one of your text messages | The text goes back into the field ("Editing message"); saving updates it on both devices and shows *edited* next to the time |
| **Copy** | only text | Copies the messages oldest first, one per line |
| **Forward** | any messages | Pick one or more chats; copies are sent (attachments as new files) through the normal outbox |
| **Delete** | any | **Delete for me** removes them from this device (optionally with their media). **Delete for everyone**, offered when all are your own sent messages, leaves "This message was deleted" on both devices and deletes the files |

**Reactions.** A long press also floats a bar of six quick reactions over
the message, at its side (below it when there's no room above), with
**+** for the full picker. The bar starts as 👍 ❤️ 😂 😮 😢 🙏 and then
shows the emoji you react with most (counts kept in the settings box,
`reactionCounts`; `features/chat/reaction_usage.dart`). Your current
reaction is highlighted; tapping it again removes it. Selecting a second
message hides the bar.

Each side has one reaction per message, shown as chips under the bubble:
theirs, then yours (outlined), or one chip counting **2** when they're the
same. Chips pop in when they appear. Tapping your chip takes your reaction
back; tapping theirs reacts with the same emoji. There's no double-tap to
react: it would make every single tap on a message wait to be sure it
isn't a double-tap.

**Swipe to reply.** On touch screens, drag a message towards the right
(left in right-to-left languages) to reply to it, without selecting it
first. A reply icon fades in behind the message; past about 64 px the
phone ticks once, and letting go there starts the reply. A shorter drag
does nothing, and the message springs back either way. Mouse drags don't
count, and swiping is off while selecting. Screen readers get **Reply** as
an action on each message. See `widgets/swipe_to_reply.dart`.

On desktop, **Esc** cancels a reply or edit. **Clear chat** (menu) deletes
every message with the peer on this device and keeps the contact.

Reactions, edits and deletions reach the other device as soon as it is
connected, after any messages still waiting; a device on AirChat 1.0/1.1
doesn't get them (see [protocol 4.7](../transport/protocol.md#47-replies-and-message-actions)).
Muting single chats is not built yet.

## Drag and drop, paste (desktop)

Files dropped on the chat, and files or images pasted into the message
field, are sent after a confirmation. See
[desktop](../platforms/desktop.md#sending-files-by-drag-and-drop).

## File transfers

While a file is sent or received its status line shows progress, speed and
time left ("45% · 1.2 MB/s · 12 sec left"; speed is a moving average, time
left appears after a second). The **×** button cancels it, running, paused
or still waiting to be sent:

- **Cancelling an upload** stops it on both devices; it shows
  *Cancelled · Tap to send again*, and is not retried on reconnect.
- **Cancelling a download** deletes what was received; the sender sees the
  transfer as cancelled.
- **Sending it again** (after a cancel by either side, or a failure) reuses
  the same message on both devices: the receiver's cancelled or failed
  bubble starts over from 0% and finishes like a new file
  (`MessageRepository.restartIncoming`). A finished, running or deleted
  message is left as it is.
- A device on AirChat 1.0/1.1 isn't told; the transfer just stops here.

## Voice notes and the gallery

Voice notes show a waveform read from the recording itself (16-bit WAV),
so notes from older versions get one too. Tap or drag it to seek; the time
shows the length until played. Other audio files fall back to a slider.

Playback belongs to the chat, not to the bubble
(`shared/media/voice_playback.dart`): one player per chat, made on first
play, plays one note at a time; starting another stops the current one.
The message list drops bubbles that scroll out of view, so a player inside
the bubble used to stop as soon as you scrolled away; now the note keeps
playing, and its bubble shows the right position when it comes back. The
chat screen and its gallery keep the player alive; leaving the chat stops
it. Notes don't play on into the next one yet.

**Media and files** (chat menu, or *See all* in contact info) opens the
chat's gallery: photos and videos, files, and voice notes in tabs, grouped
by month, with the space they take on this device. Contact info previews
the latest 9 photos and 3 files.

## Search

**Search** (⋮ menu, or Ctrl/⌘+F) searches this chat's text messages (not
deleted ones), case-insensitively. Results show newest first with the match
highlighted; tapping one closes search and scrolls to the message,
highlighting it briefly. While there is text in the field, a **×** at its
end clears it (search stays open); the back arrow or Back closes search.

Search is a substring match (`LIKE`), so it also finds text inside words.
Measured with 100,000 messages: 16–42 ms on a desktop, so even a slow phone
stays well under a quarter of a second. A full-text index (FTS5) was
considered and not added: it would only match whole words or prefixes, and
the speed isn't needed at chat sizes.

## Contact info

Avatar, name and status (connected, on this network, *Connecting…* while
an attempt runs, or last seen); the **Security code** row (not exchanged
yet, not verified, verified, or changed); the **Connection** section
(`contact_connection.dart`); then the chat's photos and videos in a grid
and its files in a list, each opening like they do in the chat.

**Connection:**

- **Connect automatically** (`peers.auto_connect`, on by default):
  reconnect to this device by itself whenever it can be reached, also
  after a network change and on another subnet. Off, AirChat only connects
  when there is something to send, during a call, or when the user opens
  it from Nearby. See [discovery](../transport/discovery.md#reconnecting).
- **Behind a router**, shown when the device's last connection came
  through NAT: this device can't dial it, it connects here by itself.
- **Known addresses**: where the device was reached (up to five, latest
  first, marked when the device connected to us), and **Try now**, which
  dials them at once whatever the backoff.
- **Recently**: the last three [connection log](settings.md#connection-log)
  entries about this device.

The chat header uses the same status line (`ConnectionStateProvider.statusOf`). On large windows it is a third pane beside the chat (tapping the
name or ⋮ → *Contact info* toggles it); otherwise it opens as its own page
(`/contact/<peerId>`).

## Notifications

A notification is shown for an incoming message only while AirChat is in
the background, and only if **Message notifications** is on in
[settings](settings.md). The chat on screen is recorded in
`connectionStateProvider.inChatUserId`; messages arriving there while the
app is in the foreground are marked read straight away.

**One notification per chat**, as in WhatsApp. `MessageThreads`
(`lib/core/notifications/message_threads.dart`) keeps, for each chat with a
notification showing, its messages since AirChat was last opened, and
`NotificationUtil.showMessage` shows that chat's notification again with
all of them: same id every time (`MessageThreads.idFor`, an FNV-1a hash of
the peer id, so it also matches after a restart), so it replaces the one
before instead of adding another.

- **Lines.** Each message is a line, named like the chat list does
  (`fileNotice`): the text; `📷 Photo` / `🎥 Video` / `👾 GIF` with the
  caption if any; `🎤 Voice message`; `🎵` or `📄` with the file name;
  `💟 Sticker`. Photos and videos without a caption that come one after
  another (an album) share one line: `📷 4 photos and 1 video`. The newest
  8 lines are kept; the count covers every message.
- **Android.** A MessagingStyle notification per chat (the lines stack
  under the sender's name), category *message*, all in one group. Once two
  or more chats have one, a group summary is added: InboxStyle, "5
  messages from 2 chats", one line per chat; tapping it just opens AirChat.
- **Windows, Linux.** The same notification id replaces the toast (Windows
  tag, Linux `replaces_id`). Title is the name, with "· 3 messages" once
  there are more than one; the body is the newest 3 lines.
- **iOS, macOS.** As desktop, plus `threadIdentifier` = peer id so the
  system stacks a chat's notifications.
- **Sound once per burst.** After a chat's notification sounds, updates to
  it within 3 seconds (`MessageThreads.quietFor`) are silent, so a 10-photo
  album sounds once. Another chat sounds on its own.
- **Clearing.** Returning to AirChat clears all of its notifications
  (`NotificationUtil.cancelAll`) and forgets the chats, so the next message
  starts a fresh notification. A notification swiped away is not noticed:
  the chat's next message shows it again with the earlier lines, as unread
  messages still are.

Edits and deletions from the sender don't change a notification that is
already showing.

**Tapping a notification** brings AirChat to the front (on desktop, also
out of the tray) and opens what it is about. The payload says what:
`chat=<peerId>` for messages and files, `call=<peerId>` for incoming calls
(`NotificationTarget`).

- A message notification opens that chat: beside the list on wide windows,
  as a page otherwise. Other pages close first, except the full calling
  screen, which stays.
- A call notification opens the call while it is still ringing.
- A tap that launched the app is handled once the first frame is up
  (`getNotificationAppLaunchDetails` on Android, iOS and macOS; on Windows
  the plugin reports it like any tap). Nothing opens while the first-run
  welcome is still due.

`NotificationUtil` queues taps (`tapped`, `nextTap`) because they can come
before the UI exists. `NotificationTapListener` (in `AirChatRoot`) handles
them, and asks the home screen to open a chat through
`openChatRequestsProvider`. Starting AirChat from a click when it isn't
running needs extra setup on Windows; see [Windows](../platforms/windows.md#notifications).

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
- **Scan code** (phones and macOS): scan the other device's
  [QR code](qr.md) instead of comparing digits; the dialog then shows the
  new state.

Before the first v2 connection there is no key yet, and the dialog says so.

## Tests

- `test/shared/media/media_viewer_test.dart`: opening at the right item
  with sender and counter, swipe and arrow keys, Esc, drag to close or
  spring back, tap hiding the bars, double-tap zoom locking paging,
  a pinch that drifts sideways zooming instead of paging, swiping and
  drag-to-close from a video page, a video next door not loaded. Video playback and thumbnails need the
  native media library, so they are checked on a device.
- `test/data/transfer_meter_test.dart`, `test/shared/media/waveform_test.dart`:
  speed/time-left maths and WAV waveform reading.
- `test/data/chat_service_test.dart` (cancelling transfers, sending a
  cancelled or failed file again),
  `test/transport/lan/file_transfer_v2_test.dart` (cancel by either side,
  cancel while queued).

- `test/features/chat/chat_view_test.dart`: reply, swipe to reply (full,
  short, mouse, while selecting), the first message of a day at its side,
  edit (own text only), the reaction bar (react, usage order, current
  highlighted, hidden for two messages, **+** opening the picker), chips
  (taking yours back, joining theirs), big emoji, the composer's emoji
  panel and Esc, a keyboard GIF sent at once with its badge (and unreadable
  keyboard content refused), a keyboard sticker sent as a sticker and
  shown without a bubble, react and delete for everyone, delete-for-me only for
  their messages, search and jump, the chat keeping its voice-note player
  alive; photos sent together showing as one 2x2 album, album tiles
  selected one by one, "Sending 2 of 3" with a tile's progress; the field,
  its icons and the send/record button all 48 high with their bottoms
  lined up (also with three lines); the attach sheet's tabs, and a file
  shared before picked in Recent and sent again.
- `test/features/chat/albums_test.dart`: which messages form albums
  (order, direction, text between, the gap between neighbours, replies,
  deleted, stickers, files, a new day), splitting past 10, and that every
  album size's rows hold all its tiles.
- `test/features/chat/media_send_preview_test.dart`: recipient and count,
  sending all in order, a thumbnail showing its item, removing one,
  removing the last or cancelling sending nothing, adding more (skipping
  repeats), accessibility.
- `test/shared/emoji/emoji_text_test.dart`: what counts as one emoji
  (flags, keycaps, skin tones, families) and as an emoji-only message.
- `test/features/chat/reaction_usage_test.dart`: quick-bar order from use
  counts, ties, and recording.
- `test/shared/media/voice_playback_test.dart`: play/pause, one note at a
  time, seeking an unloaded note, unreadable files, a note that keeps
  playing after scrolling out of view, stopping when the chat is left.
- `test/data/chat_actions_test.dart`: replies, reactions (any single emoji
  accepted, text and several emoji refused), edits, deletion
  for everyone, the action outbox and v1 peers, forwarding order, search.

- `test/features/chat/message_bubble_test.dart`: the status line for each
  delivery state (ticks, waiting, failed with retry, paused at N%),
  bubble taps and long presses, and the chat-list previews.
- `test/shared/format/time_format_test.dart`: the 12-hour clock, local
  time zone, list times, day separators, last seen, lengths of time (as a
  clock and in words, reading stored call lengths) and sizes.
- `test/features/home/home_shell_test.dart` opens a chat beside the list.
