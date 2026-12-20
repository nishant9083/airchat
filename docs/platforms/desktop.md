# Desktop (Windows, macOS, Linux)

What the desktop apps add on top of the shared UI. Code:
`lib/app/desktop/desktop_tray.dart`, `lib/app/shortcuts.dart`,
`lib/features/chat/send_files.dart`.

## System tray

AirChat puts an icon in the system tray (menu bar on macOS). Closing the
window **hides it to the tray** instead of quitting, so the app keeps
receiving messages and files and other devices can still reach it. New
messages then show a notification, because a hidden window counts as being
in the background.

- Click the tray icon to show the window again.
- Right-click it for **Show AirChat** and **Quit AirChat**. Quit stops the
  chat service and closes connections before exiting.
- **Settings → Connection → Keep running in the tray** (`closeToTray`, default on)
  turns this off: closing the window then quits.

If the desktop has no tray (some Linux setups), the tray is skipped and
closing the window quits as usual. Packages: `tray_manager` and
`window_manager`, pinned to 0.5 (0.9 of `tray_manager` moved to a new native
API that is not used yet).

## Sending files by drag and drop

Drag files from the file manager onto an open chat. The chat shows
*Drop to send to …*; dropping asks for confirmation, listing the files and
their total size, then sends each as its own message (photos, videos and
audio by extension, everything else as a file). Folders are skipped and
counted in the dialog. Package: `desktop_drop` 0.8 (0.9 conflicts with
`file_picker` 13 over `cross_file`).

## Paste

In the message field, Ctrl+V (⌘V on macOS) checks the clipboard:

1. Files copied in the file manager are sent, after the same confirmation.
2. An image (a screenshot, say) is saved as
   `Pasted image <date> <time>.png` and sent after confirmation.
3. Anything else pastes as text.

Package: `pasteboard`.

## Keyboard shortcuts

⌘ replaces Ctrl on macOS. **Ctrl+/** shows this list in the app (also under
Settings → Help → Keyboard shortcuts).

| Keys | Action |
|---|---|
| Ctrl+1 / 2 / 3 | Chats, Nearby, Calls |
| Ctrl+K | Search the list |
| Ctrl+F | Search in the open chat |
| Ctrl+V | Paste text, an image or copied files |
| Ctrl+B / Ctrl+I | Bold / italic for the selected text ([formatting](../features/chat.md#formatting)) |
| Ctrl+Shift+X / Ctrl+Shift+M | Strikethrough / monospace |
| Ctrl+Z / Ctrl+Shift+Z or Ctrl+Y | Undo / redo in the [photo editor](../features/photo-editor.md) |
| Enter | Send |
| Shift+Enter | New line |
| Esc | Cancel reply or edit, close search, close the chat |
| Ctrl+, | Settings |
| Ctrl+/ | Shortcut list |

The list lives in `shortcutList()`; keep it, this table and the bindings in
step.

## One instance

Opening AirChat while it's already running (Start menu, launcher, dock)
shows the running window, also when it's hidden in the tray, instead of
starting a second copy that would clash on the network ports and write the
same database.

`lib/app/desktop/single_instance.dart`, first thing in `bootstrap()`: the
first instance listens on loopback TCP **40403**. A later one sends
`airchat:show:<user>`, plus a tab and a payload when it has something to
hand over (`share=<file>` for a [share](../features/share.md#windows)); the
first shows its window, takes the payload and answers `ok`, and the later
one exits before opening any storage.

- Another user's AirChat on the same machine answers `busy`, and both keep
  running (their LAN ports still clash: one machine, one AirChat user).
- If something else holds port 40403, AirChat runs without the check.

## Tests

- `test/features/home/home_shell_test.dart`: tab, search and help shortcuts.
- `test/features/chat/send_files_test.dart`: kinds by extension, folders
  skipped, pasted image naming, the confirmation dialog.
- `test/app/desktop/single_instance_test.dart`, over real loopback sockets:
  hand-over to the first instance, another user left alone, a foreign
  program on the port, a stray line not activating, and claiming again
  after the first quits.

Not covered by automated tests: the tray, real drag and drop and the native
clipboard (they need a desktop session); check them by hand.
