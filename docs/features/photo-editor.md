# Photo editor

Before a photo is sent, it can be drawn and written on: circle something,
underline it, add a note. The editor is part of the send preview, so it
works for photos from the attachment menu, the gallery, drag and drop, paste
and **Share → AirChat**. It runs on every platform, with no plugins.

## What the user sees

1. In the send preview, the **Edit** (pencil) button in the top bar opens the
   current photo in the editor. Videos and GIFs have no Edit button (a GIF
   would lose its animation). Photos picked in the attach sheet reach the
   preview through **Next**.
2. Choose a tool at the bottom:
   - **Pen:** draw freehand. A tap makes a dot.
   - **Highlighter:** a wider, see-through line with square ends.
   - **Text:** type a note. It's placed in the middle of the photo, or where
     you tapped on it.
3. Pick a colour from the row of dots. The slider sets the pen size. With
   text, **Text on a box** puts the text on a box of that colour, in black or
   white, whichever is easier to read.
4. Text can be dragged, pinched to resize and twisted to turn. Tap it to
   change the words, the colour or the box. Delete all its text to remove
   it.
5. **Undo** (Ctrl+Z / ⌘Z on desktop) takes back the last change: a stroke,
   a new text, a move or an edit. **Redo** (Ctrl+Shift+Z or Ctrl+Y /
   ⌘⇧Z) puts it back; making a new change drops what was undone.
6. **Done** saves the edits and returns to the send preview, where the
   edited photo replaces the original. Its caption stays with it.
   **×** or Back, after a change, asks **Discard changes?** first.
7. **Edit** again on the same photo carries on where **Done** left off:
   the marks are still movable and changeable, and Undo and Redo still go
   back and forward through everything done before. Undo everything and
   press Done, and the original goes; Redo can still bring the marks back
   later. This lasts until the photos are sent or the preview is
   cancelled.

The photo on your device is never changed. The edits go into a copy.

## How it works

Code: `lib/features/chat/media_editor/`.

| File | Job |
|---|---|
| `marks.dart` | The model: `StrokeMark` (points, colour, width, highlighter), `TextMark` (text, colour, centre, scale, rotation, filled) and `MarkHistory` (the marks with their undo and redo stacks) |
| `mark_painter.dart` | Draws marks on a `Canvas` and hit-tests text marks. Used by both the screen and the export |
| `photo_export.dart` | Decodes the photo, draws the photo and its marks at full size, encodes the result and saves it |
| `photo_editor.dart` | The editor screen: `showPhotoEditor(context, path:, editedPath:, history:)` returns a `PhotoEdit` (the file to send and its `MarkHistory`), or null if nothing changed |

- **Fractions, not pixels.** Every position and size is stored as a fraction
  of the photo's width and height. The same marks line up whether the photo
  is shown 400 px wide on screen or saved 2560 px wide.
- **One painter for both.** The screen and the saved file draw with the same
  functions, so the saved photo matches what was on screen.
- **Undo and redo.** `MarkHistory` holds the marks plus two stacks of
  earlier and undone mark lists. It's immutable: each step makes a new
  history, and the lists are never changed in place (they share their
  marks, so a long history is cheap). A move or pinch counts as one step,
  even if a second finger joins part-way.
- **Orientation.** The engine's decoder applies the EXIF orientation, so
  portrait phone photos come out the right way up. The saved copy has no
  EXIF data, so GPS location and camera details are left out too.
- **Size.** The copy is at most 2560 px on its long side
  (`maxEditedPhotoSide`).
- **Format.** The copy is a JPEG at quality 90 (`editedPhotoQuality`). The
  engine draws it and hands the raw pixels (moved, not copied) to a
  background isolate, where the `image` package encodes them, so the UI
  keeps running. JPEG has no transparency: see-through parts of a PNG come
  out white.
- **Where copies go.** Copies are saved in `<app cache>/edited_photos/<time>/`
  as `<original name>_edited.jpg`. Sending copies a file into AirChat's
  Sent folder before its message is stored, so a copy isn't needed once
  it's been sent.
- **Editing again.** The send preview remembers, for each photo, the
  original of its edited copy and its `MarkHistory`. Edit always reopens
  the **original** with that history, so nothing gets drawn onto an
  already-drawn copy. The old copy is deleted when a new one replaces it.
  If the marks end up as they were saved (undone and redone back), the
  same copy is kept and only the history is updated.
- **Cleaning up** (`deleteEditedCopies`, which only touches files in the
  edited-photos folder):
  - the preview deletes a copy when its photo is removed or edited again,
    and all of its copies if it's cancelled;
  - after sending, the composer (`_previewAndSend`, `_sendPicked`) and
    **Share → AirChat** delete the copies they sent;
  - at startup, `clearEditedPhotos()` empties the folder in case the app
    stopped part-way through a send.

## Not yet

- Crop and rotate.
- Emoji and stickers on photos.
- Blur or pixelate (to hide faces or numbers).
- Editing videos.
