# Photo editor

Before a photo is sent, it can be cropped, turned, drawn and written on:
cut it down to what matters, circle something, underline it, add a note. The editor is part of the send preview, so it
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
   - **Crop and rotate:** see below.
3. Pick a colour from the row of dots. The slider sets the pen size. With
   text, **Text on a box** puts the text on a box of that colour, in black or
   white, whichever is easier to read.
4. Text can be dragged, pinched to resize and twisted to turn. Tap it to
   change the words, the colour or the box. Delete all its text to remove
   it.
5. **Undo** (Ctrl+Z / ⌘Z on desktop) takes back the last change: a stroke,
   a new text, a move, an edit, or a crop and turn. **Redo** (Ctrl+Shift+Z or Ctrl+Y /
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

### Crop and rotate

**Crop and rotate** (the crop icon among the tools) shows the whole photo
with a frame on it; what's outside the frame is dimmed.

- Drag a **corner** or an **edge** to resize the frame, the **middle** to
  move it. It can't get smaller than 48 px on screen.
- A shape along the bottom holds the frame to it: **Free**, **Original**
  (the photo's own shape), **Square**, **4:3**, **3:4**, **16:9**, **9:16**.
  Picking one makes the largest frame of that shape around where the frame
  was. With a shape, the corners keep it and the edges don't drag.
- **Rotate left** turns the photo a quarter anticlockwise, frame and all
  (a 4:3 frame becomes 3:4).
- **Reset** brings back the whole photo, unturned.
- **Apply** keeps it, as one step that Undo can take back. **×** or Back
  leaves crop mode with nothing changed.

Marks stay where they were on the photo: they're turned with it, and ones
outside the crop come back if the crop is undone or widened later. Text
added after a crop or turn is upright and the same size on screen as
before, and so is a pen line.

## How it works

Code: `lib/features/chat/media_editor/`.

| File | Job |
|---|---|
| `marks.dart` | The model: `StrokeMark` (points, colour, width, highlighter), `TextMark` (text, colour, centre, scale, rotation, filled), `EditState` (the marks, the crop and the quarter turns) and `EditHistory` (a state with its undo and redo stacks) |
| `photo_frame.dart` | `PhotoFrame`: the crop and turn as one transform: `apply` sets a canvas up to draw the result, `toPhoto` takes a touch back to the original photo; `turnRect` for turning a crop with the photo |
| `crop_box.dart` | `CropBox`, the crop frame with its corner and edge grips; `CropAspect` and `fitCropRatio` for the shapes |
| `mark_painter.dart` | Draws marks on a `Canvas` and hit-tests text marks. Used by both the screen and the export |
| `photo_export.dart` | Decodes the photo, draws it cropped and turned with its marks at full size, encodes the result and saves it |
| `photo_editor.dart` | The editor screen and its crop mode: `showPhotoEditor(context, path:, editedPath:, history:)` returns a `PhotoEdit` (the file to send and its `EditHistory`), or null if nothing changed |

- **Fractions, not pixels.** Every position and size is stored as a fraction
  of the original photo's width and height, and so is the crop. The same
  marks line up whether the photo is shown 400 px wide on screen or saved
  2560 px wide.
- **Crop and turn as a frame.** Marks are never moved by a crop or turn:
  they stay on the original photo. `PhotoFrame` moves, turns (quarter
  turns clockwise, after the crop) and clips the canvas instead, and the
  whole photo with its marks is drawn through it. Touches go back through
  `toPhoto`, so drawing on a turned, cropped photo lands in the right place.
  New marks are made smaller by `relativeWidth` (how much of the photo's
  width is shown), so they look as big on screen as they would uncropped.
- **One painter for both.** The screen and the saved file draw with the same
  functions, so the saved photo matches what was on screen.
- **Undo and redo.** `EditHistory` holds the current `EditState` (marks,
  crop, turns) plus two stacks of earlier and undone states. It's
  immutable: each step makes a new history, and mark lists are never
  changed in place (states share their marks, so a long history is cheap).
  A move or pinch counts as one step, even if a second finger joins
  part-way; so does a crop, however long it took to set.
- **Orientation.** The engine's decoder applies the EXIF orientation, so
  portrait phone photos come out the right way up. The saved copy has no
  EXIF data, so GPS location and camera details are left out too.
- **Size.** The copy is the cropped part at the photo's own resolution,
  at most 2560 px on its long side (`maxEditedPhotoSide`).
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
  original of its edited copy and its `EditHistory`. Edit always reopens
  the **original** with that history, so nothing gets drawn onto an
  already-drawn copy and a crop can be widened again. The old copy is
  deleted when a new one replaces it. If the edits end up as they were
  saved (undone and redone back), the same copy is kept and only the
  history is updated.
- **Cleaning up** (`deleteEditedCopies`, which only touches files in the
  edited-photos folder):
  - the preview deletes a copy when its photo is removed or edited again,
    and all of its copies if it's cancelled;
  - after sending, the composer (`_previewAndSend`, `_sendPicked`) and
    **Share → AirChat** delete the copies they sent;
  - at startup, `clearEditedPhotos()` empties the folder in case the app
    stopped part-way through a send.

## Not yet

- Emoji and stickers on photos.
- Blur or pixelate (to hide faces or numbers).
- Editing videos.
