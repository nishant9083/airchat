# Sharing to AirChat

AirChat appears in the system share menu, so photos, videos, files, links
and text can be sent from any other app: **Share → AirChat**, choose one or
more chats, send.

| Platform | Where AirChat shows up |
|---|---|
| Android | The share sheet of every app (`ShareReceiverActivity`) |
| Windows | The Windows share window, when installed from the **MSIX** (the portable zip can't register) |
| iOS, macOS, Linux | Not yet: iOS and macOS need a share extension; Linux has no system share menu |

## What the user sees

1. **Share → AirChat** in another app.
2. AirChat opens on **Send to…**: the title says what was shared ("2 photos
   and 1 video", "3 files", "A link", "Text"), with a search field and the
   chat list.
3. Tap chats to choose them (several at once). Shared text or a link goes
   into an editable **Message** field; shared files show as a strip of
   thumbnails.
4. **Send**, or **Next** when photos or videos are included: the usual send
   preview opens to add captions or remove some, then sends.
5. Sent to one chat → that chat opens. Sent to several → back where you
   were, with "Sent to N chats".

Photos and videos go first, then other files, then the message, to each
chosen chat in turn. Devices that are away get them through the outbox like
any other message. Closing **Send to…** (×, Back) cancels.

- **No chats yet:** the page says so; a chat has to exist first (open a
  device under Nearby).
- **First run:** a share that arrives before the welcome flow is finished
  waits and opens once a name is saved.
- **Several shares in a row** each open their own page.
- **Limits:** at most 100 files and 65,536 characters of text from one
  share.

## How it works

`lib/features/share/`:

| File | What |
|---|---|
| `shared_content.dart` | `SharedContent`: files, text and the folder of copies AirChat made; reads what the platform handed over (`fromMap`), summary text |
| `share_inbox.dart` | `ShareInbox`: collects shares from the platform and queues them (`shareInboxProvider`) |
| `share_listener.dart` | At the app root: starts the inbox and opens `/share` for each pending share |
| `share_page.dart` | **Send to…**, and `sendShared` (the sending itself) |

### Android

`ShareReceiverActivity` handles `ACTION_SEND` and `ACTION_SEND_MULTIPLE` for
any type. It's a separate, invisible activity, so the share never replaces
what AirChat had open:

1. On a background thread it copies each shared `content://` item into
   `cache/shared/<uuid>/` (sharing apps only grant access for a moment) and
   reads any text. An item that can't be read is skipped without dropping
   the rest, and a provider that refuses the file-name query leaves the
   name from the link. If nothing could be read, it hands over only why
   (`{error: "permission denied"}`), and AirChat shows "Couldn't open the
   shared file: permission denied".
2. It queues the result in `SharedInbox` and starts AirChat like the
   launcher would: the running app comes forward, or a new one starts.
3. `MainActivity` tells Dart over the `airchat/share` channel
   (`available`); Dart takes everything queued with `takePending`. Shares
   that arrived before Flutter was running are taken when the inbox starts.

### Windows

The MSIX declares a `windows.shareTarget` (any file type, text, links).
`dart run msix:build` makes the package layout, `windows/packaging/
add_share_target.ps1` adds the declaration to its `AppxManifest.xml` (the
`msix` package has no option for it), and `dart run msix:pack` packs and
signs it. CI does all three.

When Windows starts AirChat for a share, the runner
(`windows/runner/share_activation.cpp`) reads it with the WinRT
`ShareOperation`: file paths as they are (files without a path on disk are
copied into `%TEMP%\AirChat-share-<n>\`), plus text or a link. It writes
them to `%TEMP%\AirChat-share-<n>.json`, reports the share complete, and
passes `--share=<that file>` to Dart. If AirChat was already running, the
new copy hands `share=<file>` to it through the
[one-instance](../platforms/desktop.md#one-instance) port and exits.

### Safety

- Only files that exist are taken; text is cut at the limit.
- AirChat deletes only the copies it made itself, after sending or when the
  share is cancelled, never the user's own files. A folder counts as
  AirChat's only if it sits directly in the shares folder with the expected
  name (`cache/shared/<uuid>` on Android, `%TEMP%\AirChat-share-<n>` on
  Windows), after the path is normalised, so `shared/..` can't stand for
  the cache.
- On Windows only `AirChat-share-<n>.json` directly in the temp folder is
  read (and then deleted).
- Android ignores `file://` paths and items from AirChat's own file
  provider.
- Why an item was skipped goes to logcat under `AirChatShare` (the
  sending app's provider, no file names).

### Apps that don't allow access

Some apps share a link to a file without giving the receiving app
permission to open it. MIUI's file manager (V1-210601) does this to
AirChat: Android answers "Permission Denial", and AirChat shows
"Couldn't open the shared file: permission denied". There's no safe way
around it; sharing the same file from another app (Gallery, WPS, Google
Files, a mail attachment) works.

## Tests

- `test/features/share/shared_content_test.dart`: reading hand-overs,
  missing files and bad values, limits, which folders may be deleted,
  summaries.
- `test/features/share/share_inbox_test.dart`: `--share=`, reading and
  deleting the runner's file, refusing files and folders that aren't
  AirChat's (including `..`), collecting from the Android channel.
- `test/features/share/share_page_test.dart`: choosing two chats, search,
  sending, and the copies being removed afterwards.
- `test/app/desktop/single_instance_test.dart`: a second instance hands its
  share over.

Not covered by tests: the Android activity and the Windows runner code
(native). Check on devices: share from the Gallery and Files apps, a link
from a browser, and several photos at once.
