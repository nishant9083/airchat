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
- **Settings → Keep running in the tray** (`closeToTray`, default on)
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
Settings → Keyboard shortcuts).

| Keys | Action |
|---|---|
| Ctrl+1 / 2 / 3 | Chats, Nearby, Calls |
| Ctrl+K | Search the list |
| Ctrl+F | Search in the open chat |
| Ctrl+V | Paste text, an image or copied files |
| Enter | Send |
| Shift+Enter | New line |
| Esc | Cancel reply or edit, close search, close the chat |
| Ctrl+, | Settings |
| Ctrl+/ | Shortcut list |

The list lives in `shortcutList()`; keep it, this table and the bindings in
step.

## Tests

- `test/features/home/home_shell_test.dart`: tab, search and help shortcuts.
- `test/features/chat/send_files_test.dart`: kinds by extension, folders
  skipped, pasted image naming, the confirmation dialog.

Not covered by automated tests: the tray, real drag and drop and the native
clipboard (they need a desktop session); check them by hand.
