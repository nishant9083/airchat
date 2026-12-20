import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// A [width] × [height] photo, all one grey.
Future<ui.Image> _photo(int width, int height) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF808080),
  );
  return recorder.endRecording().toImage(width, height);
}

Future<Color> _pixel(ui.Image image, int x, int y) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final i = (y * image.width + x) * 4;
  return Color.fromARGB(
    data.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}

/// [actual] within a few steps of [expected] in each channel.
void _expectNear(Color actual, Color expected) {
  int c(double v) => (v * 255).round();
  for (final (a, e) in [
    (actual.r, expected.r),
    (actual.g, expected.g),
    (actual.b, expected.b),
  ]) {
    expect((c(a) - c(e)).abs(), lessThan(12), reason: '$actual vs $expected');
  }
}

void main() {
  group('exportSize', () {
    test('keeps small photos as they are', () {
      expect(exportSize(1200, 800), (width: 1200, height: 800));
    });

    test('shrinks the long side to the limit, keeping the shape', () {
      expect(exportSize(4000, 3000), (width: 2560, height: 1920));
      expect(exportSize(3000, 4000), (width: 1920, height: 2560));
      expect(exportSize(100, 50, maxSide: 10), (width: 10, height: 5));
    });
  });

  testWidgets('renders the marks into the saved photo', (tester) async {
    await tester.runAsync(() async {
      final photo = await _photo(200, 100);
      final bytes = await renderEditedPhoto(
        photo,
        const EditState(
          marks: [
            // A thick red line across the middle.
            StrokeMark(
              points: [Offset(0.1, 0.5), Offset(0.9, 0.5)],
              color: Color(0xFFFF0000),
              width: 0.1,
            ),
          ],
        ),
        maxSide: 100,
      );
      photo.dispose();

      final codec = await ui.instantiateImageCodec(bytes);
      final out = (await codec.getNextFrame()).image;
      codec.dispose();
      // A JPEG: about the same colours, not exactly.
      expect(bytes.sublist(0, 2), [0xFF, 0xD8], reason: 'JPEG header');
      expect((out.width, out.height), (100, 50));
      _expectNear(await _pixel(out, 50, 25), const Color(0xFFFF0000));
      _expectNear(await _pixel(out, 50, 2), const Color(0xFF808080));
      out.dispose();
    });
  });

  /// A 200 × 100 photo: red on the left half, blue on the right.
  Future<ui.Image> halves() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(
        const Rect.fromLTWH(0, 0, 100, 100),
        Paint()..color = const Color(0xFFFF0000),
      )
      ..drawRect(
        const Rect.fromLTWH(100, 0, 100, 100),
        Paint()..color = const Color(0xFF0000FF),
      );
    return recorder.endRecording().toImage(200, 100);
  }

  Future<ui.Image> decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  }

  testWidgets('saves only the part cropped', (tester) async {
    await tester.runAsync(() async {
      final photo = await halves();
      final out = await decode(
        await renderEditedPhoto(
          photo,
          const EditState(crop: Rect.fromLTRB(0.5, 0, 1, 1)),
        ),
      );
      photo.dispose();
      expect((out.width, out.height), (100, 100));
      _expectNear(await _pixel(out, 5, 50), const Color(0xFF0000FF));
      _expectNear(await _pixel(out, 95, 50), const Color(0xFF0000FF));
      out.dispose();
    });
  });

  testWidgets('saves it turned', (tester) async {
    await tester.runAsync(() async {
      final photo = await halves();
      final out = await decode(
        await renderEditedPhoto(photo, const EditState(quarterTurns: 1)),
      );
      photo.dispose();
      // Turned clockwise: the left (red) half is on top now.
      expect((out.width, out.height), (100, 200));
      _expectNear(await _pixel(out, 50, 20), const Color(0xFFFF0000));
      _expectNear(await _pixel(out, 50, 180), const Color(0xFF0000FF));
      out.dispose();
    });
  });

  group('saving', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('edited_test'));
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('saves a copy named after the original', () async {
      final path = await saveEditedPhoto(
        Uint8List.fromList([1, 2, 3]),
        originalPath: '/photos/IMG_0042.jpg',
        dir: dir,
      );
      expect(p.basename(path), 'IMG_0042_edited.jpg');
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
      expect(await isEditedPhoto(path, dir: dir), isTrue);
      expect(await isEditedPhoto('/photos/IMG_0042.jpg', dir: dir), isFalse);
    });

    test('two edits of the same photo do not clash', () async {
      final a = await saveEditedPhoto(
        Uint8List(1),
        originalPath: 'x.jpg',
        dir: dir,
      );
      final b = await saveEditedPhoto(
        Uint8List(1),
        originalPath: 'x.jpg',
        dir: dir,
      );
      expect(a, isNot(b));
      expect(File(a).existsSync() && File(b).existsSync(), isTrue);
    });

    test('deleteEditedCopies deletes only edited copies', () async {
      final copy = await saveEditedPhoto(
        Uint8List(1),
        originalPath: 'x.jpg',
        dir: dir,
      );
      final keep = await saveEditedPhoto(
        Uint8List(1),
        originalPath: 'y.jpg',
        dir: dir,
      );
      final other = File(p.join(Directory.systemTemp.path, 'not_edited.jpg'))
        ..writeAsBytesSync([1]);
      addTearDown(() {
        if (other.existsSync()) other.deleteSync();
      });

      await deleteEditedCopies([copy, other.path], dir: dir);
      expect(File(copy).existsSync(), isFalse);
      expect(Directory(p.dirname(copy)).existsSync(), isFalse);
      expect(File(keep).existsSync(), isTrue);
      expect(other.existsSync(), isTrue);
      expect(dir.existsSync(), isTrue);
    });

    test('deleteEditedCopies with no edited paths does nothing', () async {
      // No path in an edited-photos folder: path_provider isn't asked.
      await deleteEditedCopies(['/photos/a.jpg', '/photos/b.mp4']);
      await deleteEditedCopies(const []);
    });

    test('clearEditedPhotos deletes them all', () async {
      await saveEditedPhoto(Uint8List(1), originalPath: 'x.jpg', dir: dir);
      await clearEditedPhotos(dir: dir);
      expect(dir.existsSync(), isFalse);
      // Nothing there: no error.
      await clearEditedPhotos(dir: dir);
    });
  });
}
