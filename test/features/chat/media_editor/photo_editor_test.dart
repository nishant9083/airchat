import 'dart:io';
import 'dart:ui' as ui;

import 'package:airchat/features/chat/media_editor/crop_box.dart';
import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:airchat/features/chat/media_editor/photo_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late String photoPath;

  Finder canvas() => find.byWidgetPredicate(
    (w) => w is GestureDetector && w.onScaleStart != null,
  );

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('photo_editor_test');
    photoPath = p.join(dir.path, 'photo.png');
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  /// Writes a 300 × 200 grey PNG to [photoPath].
  Future<void> writePhoto(WidgetTester tester) => tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 300, 200),
      Paint()..color = const Color(0xFF808080),
    );
    final image = await recorder.endRecording().toImage(300, 200);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File(photoPath).writeAsBytesSync(png!.buffer.asUint8List());
  });

  Future<void> open(WidgetTester tester) async {
    await writePhoto(tester);
    await tester.pumpWidget(MaterialApp(home: PhotoEditor(path: photoPath)));
    // Reading and decoding the file run on the real clock, not the test's.
    for (var i = 0; i < 50 && canvas().evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  testWidgets('shows the photo and the tools', (tester) async {
    await open(tester);
    expect(canvas(), findsOneWidget);
    expect(find.byTooltip('Pen'), findsOneWidget);
    expect(find.byTooltip('Highlighter'), findsOneWidget);
    expect(find.byTooltip('Text'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('drawing enables undo, undo disables it again', (tester) async {
    await open(tester);
    IconButton undo() => tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.undo_rounded),
    );
    expect(undo().onPressed, isNull);

    final centre = tester.getCenter(canvas());
    await tester.dragFrom(centre, const Offset(60, 20));
    await tester.pump();
    expect(undo().onPressed, isNotNull);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(undo().onPressed, isNull);
  });

  testWidgets('redo brings back what undo took; a new change drops it', (
    tester,
  ) async {
    await open(tester);
    VoidCallback? button(IconData icon) => tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, icon))
        .onPressed;
    expect(button(Icons.redo_rounded), isNull);

    final centre = tester.getCenter(canvas());
    await tester.dragFrom(centre, const Offset(60, 20));
    await tester.pump();
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(button(Icons.redo_rounded), isNotNull);

    await tester.tap(find.byTooltip('Redo'));
    await tester.pump();
    expect(button(Icons.redo_rounded), isNull);
    expect(button(Icons.undo_rounded), isNotNull);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    await tester.dragFrom(centre, const Offset(-40, 30));
    await tester.pump();
    expect(button(Icons.redo_rounded), isNull, reason: 'new stroke');
  });

  testWidgets('opens with an earlier history: undo and redo carry on', (
    tester,
  ) async {
    await writePhoto(tester);
    const stroke = StrokeMark(
      points: [Offset(0.2, 0.2), Offset(0.8, 0.8)],
      color: Colors.red,
      width: 0.02,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditor(
          path: photoPath,
          history: const EditHistory().push(const EditState(marks: [stroke])),
        ),
      ),
    );
    for (var i = 0; i < 50 && canvas().evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    VoidCallback? button(IconData icon) => tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, icon))
        .onPressed;
    expect(button(Icons.undo_rounded), isNotNull);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(button(Icons.redo_rounded), isNotNull);
  });

  testWidgets('text tool adds a text field; empty text adds nothing', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Text'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);

    // Tapping outside with nothing typed: no mark, nothing to undo.
    await tester.tapAt(const Offset(5, 120));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.undo_rounded),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('cancelling after a change asks first', (tester) async {
    await open(tester);
    await tester.dragFrom(tester.getCenter(canvas()), const Offset(40, 0));
    await tester.pump();

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoEditor), findsOneWidget);
  });

  testWidgets('crop and rotate: a mode of its own, applied as one step', (
    tester,
  ) async {
    await open(tester);
    VoidCallback? button(IconData icon) => tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, icon))
        .onPressed;

    await tester.tap(find.byTooltip('Crop and rotate'));
    await tester.pump();
    expect(find.text('Crop and rotate'), findsOneWidget, reason: 'title');
    expect(find.byTooltip('Undo'), findsNothing);
    expect(find.text('Square'), findsOneWidget);

    // A square crop, turned left, applied.
    await tester.tap(find.text('Square'));
    await tester.pump();
    await tester.tap(find.byTooltip('Rotate left'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pump();
    expect(find.text('Done'), findsOneWidget, reason: 'back to editing');
    expect(button(Icons.undo_rounded), isNotNull);

    // The photo shown is square now (the 300 × 200 photo, cropped).
    final shown = tester.getSize(canvas());
    expect(shown.width, closeTo(shown.height, 1));

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    final back = tester.getSize(canvas());
    expect(back.width / back.height, closeTo(1.5, 0.01));
  });

  testWidgets('cancelling a crop changes nothing', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Crop and rotate'));
    await tester.pump();
    await tester.tap(find.byTooltip('Rotate left'));
    await tester.pump();
    await tester.tap(find.byTooltip('Cancel crop'));
    await tester.pump();
    final size = tester.getSize(canvas());
    expect(size.width / size.height, closeTo(1.5, 0.01));
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.undo_rounded),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('dragging a corner of the crop frame makes it smaller', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Crop and rotate'));
    await tester.pump();
    final box = find.byType(CropBox);
    final rect = tester.getRect(box);
    await tester.dragFrom(
      rect.topLeft + const Offset(4, 4),
      const Offset(60, 30),
    );
    await tester.pump();
    final crop = tester.widget<CropBox>(box).rect;
    expect(crop.left, greaterThan(0));
    expect(crop.top, greaterThan(0));
    expect(crop.right, 1);
    expect(crop.bottom, 1);
  });
}
