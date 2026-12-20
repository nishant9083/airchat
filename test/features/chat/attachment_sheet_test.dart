import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/widgets/attachment_sheet.dart';
import 'package:airchat/features/chat/widgets/media_send_preview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('phone: bottom sheet', () => _tests(desktop: false));
  group('desktop: panel by the button', () => _tests(desktop: true));
}

void _tests({required bool desktop}) {
  // Picked from the Clipboard tab, the one tab that needs no device or
  // database. A missing photo shows a broken-image icon in the preview.
  final clipboard = [
    const AttachmentItem.file('/none/a.jpg', size: 10),
    const AttachmentItem.file('/none/doc.pdf', size: 20),
    AttachmentItem.text('hello'),
  ];

  /// Opens the sheet; [result] gets what it completes with.
  Future<void> open(
    WidgetTester tester,
    void Function(AttachmentResult?) result, {
    String? recipient = 'Bob',
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedFilesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: AirChatTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result(
                  await showAttachmentSheet(
                    context,
                    camera: false,
                    readClipboard: () async => clipboard,
                    recipient: recipient,
                    anchor: context,
                    desktop: desktop,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), desktop ? findsNothing : findsOneWidget);
    await tester.tap(find.text('Clipboard').last);
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String title) async {
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }

  Future<void> typeCaption(WidgetTester tester, String text) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Add a caption…'),
      text,
    );
    await tester.pump();
  }

  testWidgets('text alone is sent from the sheet', (tester) async {
    AttachmentResult? result;
    await open(tester, (r) => result = r);
    await pick(tester, 'hello');
    expect(find.byTooltip('Send'), findsOneWidget);

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    final send = result! as SendAttachments;
    expect(send.items.single.text, 'hello');
    expect(send.captions, isNull);
  });

  testWidgets('a photo goes through the preview; the caption moves onto it', (
    tester,
  ) async {
    AttachmentResult? result;
    await open(tester, (r) => result = r);
    await pick(tester, 'a.jpg');
    await typeCaption(tester, 'look');
    expect(find.byTooltip('Next'), findsOneWidget);

    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaSendPreview), findsOneWidget);
    expect(find.text('Send to Bob'), findsOneWidget);
    expect(find.text('look'), findsOneWidget, reason: 'caption carried over');

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    final send = result! as SendAttachments;
    expect([for (final i in send.items) i.path], ['/none/a.jpg']);
    expect(send.caption, isEmpty);
    expect(send.captions, {'/none/a.jpg': 'look'});
  });

  testWidgets('with text picked too, the caption stays a message', (
    tester,
  ) async {
    AttachmentResult? result;
    await open(tester, (r) => result = r);
    await pick(tester, 'hello');
    await pick(tester, 'a.jpg');
    await typeCaption(tester, 'look');

    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('look'), findsNothing);

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    final send = result! as SendAttachments;
    // The order picked: the text, then the photo.
    expect(send.items.first.text, 'hello');
    expect(send.items.last.path, '/none/a.jpg');
    expect(send.caption, 'look');
    expect(send.captions, {'/none/a.jpg': null});
  });

  testWidgets('other files picked with a photo show in the preview too', (
    tester,
  ) async {
    AttachmentResult? result;
    await open(tester, (r) => result = r);
    await pick(tester, 'doc.pdf');
    expect(find.byTooltip('Send'), findsOneWidget, reason: 'no photo yet');
    await pick(tester, 'hello');
    await pick(tester, 'a.jpg');
    await typeCaption(tester, 'look');

    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget, reason: 'the PDF and photo');
    expect(find.text('doc.pdf'), findsOneWidget);

    await tester.tap(find.byTooltip('Send 2'));
    await tester.pumpAndSettle();
    final send = result! as SendAttachments;
    // The files in place of the first one picked, the text after them.
    expect(
      [for (final i in send.items) i.path ?? i.text],
      ['/none/doc.pdf', '/none/a.jpg', 'hello'],
    );
    expect(send.caption, 'look', reason: 'not only photos: a message');
    expect(send.captions, {'/none/doc.pdf': null, '/none/a.jpg': null});
  });

  testWidgets('back from the preview keeps the sheet and its picks', (
    tester,
  ) async {
    AttachmentResult? result;
    var done = false;
    await open(tester, (r) {
      result = r;
      done = true;
    });
    await pick(tester, 'a.jpg');
    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaSendPreview), findsNothing);
    expect(done, isFalse);
    expect(result, isNull);
    expect(find.byTooltip('Next'), findsOneWidget, reason: 'still picked');
  });

  testWidgets('without a recipient there is no preview', (tester) async {
    AttachmentResult? result;
    await open(tester, (r) => result = r, recipient: null);
    await pick(tester, 'a.jpg');
    expect(find.byTooltip('Next'), findsNothing);

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaSendPreview), findsNothing);
    expect((result! as SendAttachments).captions, isNull);
  });
}
