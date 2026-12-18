import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/chat/widgets/media_send_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
}
