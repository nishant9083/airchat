import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/home/widgets/chat_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

MessageRow msg({
  bool outgoing = true,
  MessageKind kind = MessageKind.text,
  DeliveryStatus delivery = DeliveryStatus.sent,
  String body = 'hi',
  TransferState? transferState,
  double? transferProgress,
  String? fileName,
  String? callDuration,
}) => MessageRow(
  peerId: 'bob',
  id: 'm1',
  outgoing: outgoing,
  kind: kind,
  body: body,
  createdAt: DateTime(2026, 12, 13, 14, 5),
  delivery: delivery,
  isRead: false,
  fileName: fileName,
  transferState: transferState,
  transferProgress: transferProgress,
  callDuration: callDuration,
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
      expect(find.text('14:05'), findsOneWidget);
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
      expect(find.text('14:05'), findsNothing);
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
      expect(find.text('14:05'), findsOneWidget);
      expect(find.byIcon(Icons.done), findsNothing);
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
      'Missed call',
    );
    expect(
      previewOf(msg(kind: MessageKind.call, callDuration: '01:02')).$2,
      'Call · 01:02',
    );
  });
}
