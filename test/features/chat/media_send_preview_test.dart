import 'dart:io';
import 'dart:ui' as ui;

import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/chat/media_editor/photo_editor.dart';
import 'package:airchat/features/chat/widgets/media_send_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  // Missing files: the preview shows a broken-image icon, which is enough
  // to test what's kept, removed and sent.
  const photos = ['/none/a.jpg', '/none/b.jpg', '/none/c.jpg'];

  /// Opens the preview from a button; [result] gets what it completes
  /// with.
  Future<void> open(
    WidgetTester tester,
    void Function(List<String>?) result, {
    void Function(List<String?>)? captions,
    List<String> paths = photos,
    Future<List<String>> Function()? addMore,
    Map<String, String> startCaptions = const {},
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AirChatTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final sent = await showMediaSendPreview(
                context,
                paths: paths,
                recipient: 'Bob',
                addMore: addMore,
                captions: startCaptions,
              );
              result(sent?.map((m) => m.path).toList());
              if (sent != null) {
                captions?.call([for (final m in sent) m.caption]);
              }
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows who it goes to and how many; sending returns them all '
      'in order', (tester) async {
    List<String>? sent;
    await open(tester, (r) => sent = r);
    expect(find.text('Send to Bob'), findsOneWidget);
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.byTooltip('Send 3'), findsOneWidget);

    await tester.tap(find.byTooltip('Send 3'));
    await tester.pumpAndSettle();
    expect(sent, photos);
  });

  testWidgets('a thumbnail shows its item; remove takes it out', (
    tester,
  ) async {
    List<String>? sent;
    await open(tester, (r) => sent = r);
    final thumbs = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Photo',
    );
    expect(thumbs, findsNWidgets(3));

    await tester.tap(thumbs.at(1));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Send 2'));
    await tester.pumpAndSettle();
    expect(sent, ['/none/a.jpg', '/none/c.jpg']);
  });

  testWidgets('removing the last one, or cancelling, sends nothing', (
    tester,
  ) async {
    var done = false;
    List<String>? sent = const [];
    await open(tester, (r) {
      done = true;
      sent = r;
    }, paths: const ['/none/a.jpg']);
    expect(find.text('1 item'), findsOneWidget);
    expect(find.byTooltip('Send'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(sent, isNull);

    done = false;
    await open(tester, (r) {
      done = true;
      sent = r;
    });
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(sent, isNull);
  });

  testWidgets('add more appends new picks, skipping ones already there', (
    tester,
  ) async {
    List<String>? sent;
    await open(
      tester,
      (r) => sent = r,
      paths: const ['/none/a.jpg'],
      addMore: () async => ['/none/a.jpg', '/none/d.jpg', '/none/e.jpg'],
    );
    await tester.tap(find.byTooltip('Add more'));
    await tester.pumpAndSettle();
    // Shows the first one added.
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Send 3'));
    await tester.pumpAndSettle();
    expect(sent, ['/none/a.jpg', '/none/d.jpg', '/none/e.jpg']);
  });

  testWidgets('meets the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, (_) {}, addMore: () async => const []);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('each item keeps its own caption', (tester) async {
    List<String?>? captions;
    await open(tester, (_) {}, captions: (c) => captions = c);
    final field = find.widgetWithText(TextField, 'Add a caption…');
    expect(field, findsOneWidget);

    await tester.enterText(field, '  Sunset  ');
    // To the third item: the field is empty again for it.
    final thumbs = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Photo',
    );
    await tester.tap(thumbs.at(2));
    await tester.pumpAndSettle();
    expect(find.text('Sunset'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Beach');
    // Back to the first: its caption comes back.
    await tester.tap(thumbs.at(0));
    await tester.pumpAndSettle();
    expect(find.text('  Sunset  '), findsOneWidget);

    await tester.tap(find.byTooltip('Send 3'));
    await tester.pumpAndSettle();
    expect(captions, ['Sunset', null, 'Beach']);
  });

  testWidgets('starts with the captions given', (tester) async {
    List<String?>? captions;
    await open(
      tester,
      (_) {},
      captions: (c) => captions = c,
      startCaptions: const {'/none/a.jpg': 'Hello'},
    );
    expect(find.text('Hello'), findsOneWidget);
    await tester.tap(find.byTooltip('Send 3'));
    await tester.pumpAndSettle();
    expect(captions, ['Hello', null, null]);
  });

  testWidgets('photos can be edited; GIFs cannot', (tester) async {
    // Videos can't either (only images are editable); their thumbnails
    // need providers this test doesn't set up.
    await open(
      tester,
      (_) {},
      paths: const ['/none/a.jpg', '/none/b.gif', '/none/c.png'],
    );
    expect(find.byTooltip('Edit'), findsOneWidget);
    final thumbs = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Photo',
    );
    await tester.tap(thumbs.at(1));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit'), findsNothing);
    await tester.tap(thumbs.at(2));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit'), findsOneWidget);
  });

  testWidgets('Edit opens the photo editor on the current photo', (
    tester,
  ) async {
    await open(tester, (_) {}, paths: const ['/none/a.jpg']);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final editor = tester.widget<PhotoEditor>(find.byType(PhotoEditor));
    expect(editor.path, '/none/a.jpg');
    expect(editor.editedPath, isNull);
    expect(editor.history.isEmpty, isTrue);
  });

  testWidgets('editing again keeps undo and redo until sent', (tester) async {
    // A real photo: the editor has to open it.
    final dir = Directory.systemTemp.createTempSync('preview_edit_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = p.join(dir.path, 'photo.png');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 300, 200),
        Paint()..color = const Color(0xFF808080),
      );
      final image = await recorder.endRecording().toImage(300, 200);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File(photo).writeAsBytesSync(png!.buffer.asUint8List());
    });

    Finder canvas() => find.byWidgetPredicate(
      (w) => w is GestureDetector && w.onScaleStart != null,
    );
    Future<void> openEditor() async {
      await tester.tap(find.byTooltip('Edit'));
      // Not pumpAndSettle: the spinner shown while loading never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 50 && canvas().evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    VoidCallback? button(IconData icon) => tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, icon))
        .onPressed;

    List<String>? sent;
    await open(tester, (r) => sent = r, paths: [photo]);
    await openEditor();
    // Draw, then undo it: nothing left on the photo, but Redo has it.
    await tester.dragFrom(tester.getCenter(canvas()), const Offset(60, 20));
    await tester.pump();
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(button(Icons.redo_rounded), isNotNull);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoEditor), findsNothing);

    // Back in: Redo still brings the drawing back, and Undo takes it off.
    await openEditor();
    final editor = tester.widget<PhotoEditor>(find.byType(PhotoEditor));
    expect(editor.history.canRedo, isTrue);
    expect(button(Icons.undo_rounded), isNull);
    expect(button(Icons.redo_rounded), isNotNull);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pump();
    expect(button(Icons.undo_rounded), isNotNull);
    expect(button(Icons.redo_rounded), isNull);

    // Cancel the editor (asks, as something changed), then send: the
    // original goes, since nothing was saved onto it.
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(sent, [photo]);
  });

  testWidgets('other files show as an icon, name and size, without a '
      'caption', (tester) async {
    final dir = Directory.systemTemp.createTempSync('preview_file_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pdf = p.join(dir.path, 'Report.pdf');
    File(pdf).writeAsBytesSync(List.filled(2048, 0));

    List<String?>? captions;
    await open(
      tester,
      (_) {},
      captions: (c) => captions = c,
      paths: ['/none/a.jpg', pdf],
      startCaptions: {pdf: 'not shown'},
    );
    final file = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'File Report.pdf',
    );
    expect(file, findsOneWidget, reason: 'its thumbnail');
    expect(find.text('Report.pdf'), findsNothing, reason: 'not current yet');

    await tester.tap(file);
    await tester.pumpAndSettle();
    expect(find.text('Report.pdf'), findsOneWidget);
    expect(find.text('PDF · 2.0 KB'), findsOneWidget);
    expect(find.text('Files are sent without a caption'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Add a caption…'), findsNothing);
    expect(find.byTooltip('Edit'), findsNothing);

    await tester.tap(find.byTooltip('Send 2'));
    await tester.pumpAndSettle();
    expect(captions, [null, null]);
  });
}
