import 'dart:io';
import 'dart:ui' as ui;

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
          history: const MarkHistory().push(const [stroke]),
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
}
