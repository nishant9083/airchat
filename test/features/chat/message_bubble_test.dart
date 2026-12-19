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
