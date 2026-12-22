import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/widgets/bubble_meta.dart';
import 'package:airchat/features/chat/widgets/bubble_shape.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/home/widgets/chat_list.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

MessageRow msg({
  bool outgoing = true,
  MessageKind kind = MessageKind.text,
  DeliveryStatus delivery = DeliveryStatus.sent,
  String? body,
  TransferState? transferState,
  double? transferProgress,
  String? fileName,
  String? callDuration,
  bool callVideo = false,
}) => MessageRow(
  peerId: 'bob',
  id: 'm1',
  outgoing: outgoing,
  kind: kind,
  // Only text has a body by default; on a photo it would be a caption.
  body: body ?? (kind == MessageKind.text ? 'hi' : ''),
  createdAt: DateTime(2026, 12, 13, 14, 5),
  delivery: delivery,
  isRead: false,
  fileName: fileName,
  transferState: transferState,
  transferProgress: transferProgress,
  callDuration: callDuration,
  callVideo: callVideo,
);

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: AirChatTheme.light(),
      home: Scaffold(body: Center(child: child)),
    ),
  );

  group('status line', () {
    testWidgets('sent, delivered and read ticks', (tester) async {
      await pump(tester, MessageStatusLine(msg: msg()));
      expect(find.text('2:05 PM'), findsOneWidget);
      expect(find.byIcon(Icons.done), findsOneWidget);

      await pump(
        tester,
        MessageStatusLine(msg: msg(delivery: DeliveryStatus.delivered)),
      );
      expect(find.byIcon(Icons.done_all), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Delivered')), findsOneWidget);

      await pump(
        tester,
        MessageStatusLine(msg: msg(delivery: DeliveryStatus.read)),
      );
      expect(find.bySemanticsLabel(RegExp('Read')), findsOneWidget);
    });

    testWidgets('queued messages say they are waiting', (tester) async {
      await pump(
        tester,
        MessageStatusLine(msg: msg(delivery: DeliveryStatus.queued)),
      );
      expect(find.text('Waiting for connection'), findsOneWidget);
      expect(find.text('2:05 PM'), findsNothing);
    });

    testWidgets('failed messages offer a retry', (tester) async {
      var retried = false;
      await pump(
        tester,
        MessageStatusLine(
          msg: msg(delivery: DeliveryStatus.failed),
          onRetry: () => retried = true,
        ),
      );
      await tester.tap(find.text('Failed · Tap to retry'));
      expect(retried, isTrue);
    });

    testWidgets('paused transfers show how far they got', (tester) async {
      await pump(
        tester,
        MessageStatusLine(
          msg: msg(
            kind: MessageKind.file,
            transferState: TransferState.paused,
            transferProgress: 0.426,
          ),
        ),
      );
      expect(
        find.text('Paused at 42% · resumes when connected'),
        findsOneWidget,
      );
    });

    testWidgets('incoming messages show only the time', (tester) async {
      await pump(
        tester,
        MessageStatusLine(
          msg: msg(outgoing: false, delivery: DeliveryStatus.received),
        ),
      );
      expect(find.text('2:05 PM'), findsOneWidget);
      expect(find.byIcon(Icons.done), findsNothing);
    });
  });

  group('time inside the bubble', () {
    testWidgets('a short message has its time and tick in the bubble', (
      tester,
    ) async {
      await pump(
        tester,
        MessageBubble(msg: msg(delivery: DeliveryStatus.read)),
      );
      final bubble = find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
      );
      final time = find.text('2:05 PM');
      expect(time, findsOneWidget);
      expect(find.descendant(of: bubble, matching: time), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == 'Read'),
        findsOneWidget,
      );
      // After the text, and a little lower: in the bubble's corner, but
      // not on a line of its own.
      final hi = find.text('hi');
      expect(
        tester.getBottomLeft(time).dy,
        greaterThan(tester.getBottomLeft(hi).dy),
      );
      expect(tester.getTopLeft(time).dy, lessThan(tester.getBottomLeft(hi).dy));
      expect(
        tester.getTopLeft(time).dx,
        greaterThan(tester.getTopRight(find.text('hi')).dx),
      );
    });

    testWidgets('a full last line puts the time on a line of its own', (
      tester,
    ) async {
      // Long enough to fill the bubble's width on every line.
      await pump(tester, MessageBubble(msg: msg(body: 'word ' * 60)));
      final text = find.textContaining('word');
      expect(
        tester.getTopLeft(find.text('2:05 PM')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(text).dy - 1),
      );
    });

    testWidgets('edited messages say so next to the time', (tester) async {
      await pump(
        tester,
        MessageBubble(
          msg: msg().copyWith(editedAt: Value(DateTime(2026, 12, 13, 14, 6))),
        ),
      );
      expect(find.text('edited 2:05 PM'), findsOneWidget);
    });

    testWidgets('all is well: nothing under the bubble', (tester) async {
      await pump(tester, MessageStatusLine(msg: msg(), timeInBubble: true));
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('waiting and failed are still spelled out under it', (
      tester,
    ) async {
      await pump(
        tester,
        MessageStatusLine(
          msg: msg(delivery: DeliveryStatus.queued),
          timeInBubble: true,
        ),
      );
      expect(find.text('Waiting for connection'), findsOneWidget);
      expect(find.text('2:05 PM'), findsNothing);

      await pump(
        tester,
        MessageStatusLine(
          msg: msg(delivery: DeliveryStatus.failed),
          timeInBubble: true,
          onRetry: () {},
        ),
      );
      expect(find.text('Failed · Tap to retry'), findsOneWidget);
    });

    testWidgets('a photo without a caption has its time on the picture', (
      tester,
    ) async {
      await pump(tester, MessageBubble(msg: msg(kind: MessageKind.image)));
      final meta = find.byType(BubbleMeta);
      expect(meta, findsOneWidget);
      expect(tester.widget<BubbleMeta>(meta).placement, MetaPlacement.overlay);
    });
  });

  testWidgets('a new tick pops in over the old one', (tester) async {
    await pump(tester, MessageBubble(msg: msg()));
    expect(find.byIcon(Icons.done), findsOneWidget);
    await pump(
      tester,
      MessageBubble(msg: msg(delivery: DeliveryStatus.delivered)),
    );
    // Mid-change both show, crossfading; then only the new one.
    await tester.pump(Durations.short2);
    expect(find.byIcon(Icons.done), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.done), findsNothing);
    expect(find.byIcon(Icons.done_all), findsOneWidget);
  });

  group('grouping', () {
    MessageRow at(int minute, {bool outgoing = true}) => msg(
      outgoing: outgoing,
    ).copyWith(createdAt: DateTime(2026, 12, 13, 14, minute));

    test('same side within five minutes is one group', () {
      expect(sameBubbleGroup(at(0), at(5)), isTrue);
      expect(sameBubbleGroup(at(0), at(6)), isFalse);
      expect(sameBubbleGroup(at(0), at(1, outgoing: false)), isFalse);
      expect(
        sameBubbleGroup(
          at(59),
          at(0).copyWith(createdAt: DateTime(2026, 12, 14, 0, 1)),
        ),
        isFalse,
        reason: 'a new day starts a new group',
      );
      expect(
        sameBubbleGroup(at(0), at(1).copyWith(kind: MessageKind.system)),
        isFalse,
      );
    });

    test('only the last bubble of a group has a tail', () {
      const rect = Rect.fromLTWH(0, 0, 100, 40);
      Rect bounds(BubbleGroupPosition p) => BubbleShape(
        outgoing: true,
        position: p,
      ).getOuterPath(rect).getBounds();
      expect(bounds((first: true, last: true)).right, greaterThan(100));
      expect(bounds((first: false, last: false)).right, 100);
      expect(bounds((first: true, last: false)).right, 100);
      // Theirs: on the left.
      expect(
        const BubbleShape(outgoing: false).getOuterPath(rect).getBounds().left,
        lessThan(0),
      );
    });

    test('a new group starts with a gap, grouped bubbles sit close', () {
      expect(
        bubbleTopGap((first: true, last: true)),
        greaterThan(bubbleTopGap((first: false, last: true))),
      );
    });
  });

  testWidgets('a bubble reports taps and long presses', (tester) async {
    var taps = 0;
    var longPresses = 0;
    await pump(
      tester,
      MessageBubble(
        msg: msg(body: 'hello there'),
        onTap: () => taps++,
        onLongPress: () => longPresses++,
      ),
    );
    await tester.tap(find.text('hello there'));
    await tester.longPress(find.text('hello there'));
    expect((taps, longPresses), (1, 1));
  });

  group('the row beside the bubble', () {
    // Full width, so the row is much wider than its bubble.
    Future<void> pumpRow(WidgetTester tester, Widget bubble) =>
        tester.pumpWidget(
          MaterialApp(
            theme: AirChatTheme.light(),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(width: 800, child: bubble),
              ),
            ),
          ),
        );

    // An outgoing bubble sits on the right: its row's far left is empty.
    Offset besideBubble(WidgetTester tester) =>
        tester.getTopLeft(find.byType(MessageBubble)) + const Offset(30, 12);

    testWidgets('does not open the message', (tester) async {
      var taps = 0;
      var longPresses = 0;
      await pumpRow(
        tester,
        MessageBubble(
          msg: msg(body: 'hello there'),
          onTap: () => taps++,
          onLongPress: () => longPresses++,
        ),
      );
      await tester.tapAt(besideBubble(tester));
      expect(taps, 0);
      await tester.tap(find.text('hello there'));
      expect(taps, 1);
      // Long-press still selects from anywhere on the row.
      await tester.longPressAt(besideBubble(tester));
      expect(longPresses, 1);
    });

    testWidgets('toggles the selection while selecting', (tester) async {
      var taps = 0;
      await pumpRow(
        tester,
        MessageBubble(
          msg: msg(body: 'hello there'),
          selecting: true,
          onTap: () => taps++,
        ),
      );
      await tester.tapAt(besideBubble(tester));
      await tester.tap(find.text('hello there'));
      expect(taps, 2);
    });
  });

  test('chat list previews', () {
    expect(previewOf(null).$2, 'No messages yet');
    expect(previewOf(msg(body: 'yo')), (null, 'yo'));
    expect(previewOf(msg(kind: MessageKind.image)).$2, 'Photo');
    expect(
      previewOf(msg(kind: MessageKind.image, fileName: 'GIF 2026.gif')).$2,
      'GIF',
    );
    expect(
      quoteText(msg(kind: MessageKind.image, fileName: 'clip.GIF')),
      'GIF',
    );
    expect(
      previewOf(msg(kind: MessageKind.file, fileName: 'a.pdf')).$2,
      'a.pdf',
    );
    expect(
      previewOf(msg(kind: MessageKind.call, outgoing: false)).$2,
      'Missed voice call',
    );
    expect(
      previewOf(msg(kind: MessageKind.call, callDuration: '01:02')).$2,
      'Voice call · 1 min 2 sec',
    );
    expect(
      previewOf(msg(kind: MessageKind.call, callVideo: true)).$2,
      'Video call · No answer',
    );
    expect(
      previewOf(
        msg(kind: MessageKind.call, outgoing: false, callVideo: true),
      ).$1,
      Icons.videocam_outlined,
    );
    expect(
      quoteText(msg(kind: MessageKind.call, outgoing: false, callVideo: true)),
      'Missed video call',
    );
  });

  test('a photo or video with a caption is quoted and previewed by it', () {
    final captioned = msg(kind: MessageKind.image, body: 'Sunset');
    expect(captionOf(captioned), 'Sunset');
    expect(quoteText(captioned), 'Sunset');
    expect(previewOf(captioned), (Icons.image_outlined, 'Sunset'));
    expect(previewOf(msg(kind: MessageKind.video, body: 'Clip')).$2, 'Clip');
    expect(captionOf(msg(kind: MessageKind.image, body: '')), isNull);
    // Text messages have a body, not a caption.
    expect(captionOf(msg()), isNull);
  });

  testWidgets('a caption shows under the photo', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AirChatTheme.light(),
        home: Scaffold(
          body: MessageBubble(
            msg: msg(
              kind: MessageKind.image,
              body: 'Sunset at the lake',
              fileName: 'a.jpg',
            ),
          ),
        ),
      ),
    );
    final caption = find.text('Sunset at the lake');
    expect(caption, findsOneWidget);
    // Below the 240-pixel picture.
    final top = tester.getTopLeft(find.byType(MessageBubble)).dy;
    expect(tester.getTopLeft(caption).dy, greaterThan(top + 240));
  });

  testWidgets('a call shows its type and how it went', (tester) async {
    Future<void> show(MessageRow m) => tester.pumpWidget(
      MaterialApp(
        theme: AirChatTheme.light(),
        home: Scaffold(body: MessageBubble(msg: m)),
      ),
    );
    await show(
      msg(kind: MessageKind.call, callVideo: true, callDuration: '03:10'),
    );
    expect(find.text('Video call'), findsOneWidget);
    expect(find.text('3 min 10 sec'), findsOneWidget);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);

    await show(msg(kind: MessageKind.call, outgoing: false));
    expect(find.text('Missed voice call'), findsOneWidget);
    expect(find.text('Missed'), findsOneWidget);
    expect(find.byIcon(Icons.call_missed), findsOneWidget);
  });
}
