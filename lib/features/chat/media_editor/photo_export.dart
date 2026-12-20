/// Loading a photo for the editor and saving it with its marks drawn in.
/// See docs/features/photo-editor.md.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airchat/features/chat/media_editor/mark_painter.dart';
import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:airchat/features/chat/media_editor/photo_frame.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// An edited photo is saved at most this many pixels on its long side.
/// Phone photos are often 4000+ px; this keeps the file reasonable while
/// staying sharp on any screen.
const maxEditedPhotoSide = 2560;

/// JPEG quality of an edited photo (0–100): high, since drawn lines and
/// text show JPEG blur sooner than a photo does.
const editedPhotoQuality = 90;

/// Decodes the photo at [path], turned the right way up (the engine
/// applies the EXIF orientation). Dispose it after use.
Future<ui.Image> decodePhoto(String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The size to save a [width] × [height] photo at: the same, or shrunk to
/// fit [maxSide] on its long side, keeping its shape.
({int width, int height}) exportSize(
  int width,
  int height, {
  int maxSide = maxEditedPhotoSide,
}) {
  final longSide = math.max(width, height);
  if (longSide <= maxSide) return (width: width, height: height);
  final scale = maxSide / longSide;
  return (
    width: math.max(1, (width * scale).round()),
    height: math.max(1, (height * scale).round()),
  );
}

/// [photo] edited as [state] says (cropped, turned, with its marks drawn
/// on), as JPEG bytes, shrunk to [maxSide].
///
/// The engine draws it; the JPEG is encoded on a background isolate, so
/// the UI keeps running. JPEG has no transparency: see-through parts of a
/// photo (a PNG with a transparent background) come out white.
Future<Uint8List> renderEditedPhoto(
  ui.Image photo,
  EditState state, {
  int maxSide = maxEditedPhotoSide,
}) async {
  final frame = PhotoFrame.of(
    Size(photo.width.toDouble(), photo.height.toDouble()),
    state,
  );
  final pixels = frame.outputPixels;
  final out = exportSize(
    math.max(1, pixels.width.round()),
    math.max(1, pixels.height.round()),
    maxSide: maxSide,
  );
  final size = Size(out.width.toDouble(), out.height.toDouble());
  final whole = frame.photoCanvas(size);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
  frame.apply(canvas, size);
  canvas.drawImageRect(
    photo,
    Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
    Offset.zero & whole,
    Paint()..filterQuality = FilterQuality.high,
  );
  paintMarks(canvas, whole, state.marks);
  final picture = recorder.endRecording();
  final image = await picture.toImage(out.width, out.height);
  picture.dispose();
  final ByteData? data;
  try {
    data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  } finally {
    image.dispose();
  }
  if (data == null) throw StateError('The edited photo could not be read');
  // Handed over, not copied: a 2560 px photo is about 20 MB of pixels.
  final job = (
    rgba: TransferableTypedData.fromList([
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    ]),
    width: out.width,
    height: out.height,
  );
  return Isolate.run(() => _encodeJpeg(job));
}

Uint8List _encodeJpeg(
  ({TransferableTypedData rgba, int width, int height}) job,
) {
  final pixels = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: job.rgba.materialize(),
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(pixels, quality: editedPhotoQuality);
}

/// Where edited copies go until they're sent. Sending copies them into
/// AirChat's Sent folder, so everything here can be deleted afterwards
/// (see [clearEditedPhotos]).
Future<Directory> editedPhotosDir() async => Directory(
  p.join((await getApplicationCacheDirectory()).path, _editedFolder),
);

const _editedFolder = 'edited_photos';

/// Saves [bytes] as the edited copy of the photo at [originalPath], and
/// returns the new file's path. The original is never changed.
///
/// The copy keeps the original's name with "_edited" added, since that's
/// the name the other person sees. Each copy gets its own folder so two
/// edits of the same photo don't clash.
Future<String> saveEditedPhoto(
  Uint8List bytes, {
  required String originalPath,
  Directory? dir,
}) async {
  final root = dir ?? await editedPhotosDir();
  final folder = Directory(
    p.join(root.path, '${DateTime.now().microsecondsSinceEpoch}'),
  );
  await folder.create(recursive: true);
  final name = '${p.basenameWithoutExtension(originalPath)}_edited.jpg';
  final file = File(p.join(folder.path, name));
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// Deletes all edited copies. Call it once they've been sent or the send
/// was cancelled; files that can't be deleted (still open) are left.
Future<void> clearEditedPhotos({Directory? dir}) async {
  final root = dir ?? await editedPhotosDir();
  if (!await root.exists()) return;
  try {
    await root.delete(recursive: true);
  } on FileSystemException {
    // Something is still reading a copy; it goes next time.
  }
}

/// Deletes those of [paths] that are edited copies (each with the folder
/// it was saved in); other paths are left alone. Safe to call with any
/// paths, e.g. everything that was just sent: sending has already copied
/// them into the Sent folder.
Future<void> deleteEditedCopies(
  Iterable<String> paths, {
  Directory? dir,
}) async {
  final list = paths.toList();
  // Usually nothing was edited: then don't even look the folder up.
  if (dir == null && !list.any((x) => p.split(x).contains(_editedFolder))) {
    return;
  }
  final root = dir ?? await editedPhotosDir();
  for (final path in list) {
    if (!p.isWithin(root.path, path)) continue;
    try {
      final folder = Directory(p.dirname(path));
      // Only the copy's own folder, never the root itself.
      if (p.isWithin(root.path, folder.path)) {
        await folder.delete(recursive: true);
      } else {
        await File(path).delete();
      }
    } on FileSystemException {
      // Gone already, or still open; clearEditedPhotos gets it later.
    }
  }
}

/// Whether [path] is an edited copy made by the photo editor.
Future<bool> isEditedPhoto(String path, {Directory? dir}) async {
  final root = dir ?? await editedPhotosDir();
  return p.isWithin(root.path, path);
}
