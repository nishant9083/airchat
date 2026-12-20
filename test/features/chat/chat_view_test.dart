import 'dart:io';

import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/chat/album_page.dart';
import 'package:airchat/features/chat/chat_view.dart';
import 'package:airchat/features/chat/reaction_usage.dart';
import 'package:airchat/features/chat/widgets/album_bubble.dart';
import 'package:airchat/features/chat/widgets/audio_recorder.dart';
import 'package:airchat/features/chat/widgets/composer_button.dart';
import 'package:airchat/features/chat/widgets/reaction_bar.dart';
import 'package:airchat/shared/emoji/emoji_panel.dart';
import 'package:airchat/shared/media/voice_playback.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/chat_service_test.dart' show FakeTransport;
import '../../data/test_db.dart';
import '../../transport/connection_service_test.dart' show FakeAudio;

/// Records into a file with a few bytes in it, without a microphone.
class FakeVoiceBackend implements VoiceRecorderBackend {
  final calls = <String>[];

  @override
  Future<void> ensurePermission() async {}

  @override
  Future<void> start(String path) async {
    calls.add('start');
    File(path).writeAsBytesSync([1, 2, 3]);
    _path = path;
  }

  String? _path;

  @override
  Future<String?> stop() async {
    calls.add('stop');
    return _path;
  }

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> resume() async => calls.add('resume');

  @override
  Future<void> dispose() async {}
}

/// The chat screen's message actions, over a real database.
void main() {
  late Directory dir;
  late AppDatabase db;
  late MessageRepository repo;
  late FakeTransport transport;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airchat_chatview_');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(HiveBoxes.settings);
    // The emoji picker keeps its recently used emoji here.
    SharedPreferences.setMockInitialValues({});
    db = openTestDatabase();
    repo = MessageRepository(db);
    transport = FakeTransport();
  });

  tearDown(() async {
    await db.close();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(Durations.short2));
      // Also on the test clock, so new messages finish sliding in.
      await tester.pump(Durations.short2);
    }
  }

  /// Opens the chat with Bob; [seed] adds more messages first.
  Future<void> pumpChat(
    WidgetTester tester, {
    Future<void> Function()? seed,
  }) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await PeerRepository(db).recordSeen('bob', displayName: 'Bob');
      final at = DateTime(2026, 12, 13, 10);
      await repo.insert(
        textMessage('bob', 'q1', at: at, body: 'Library at 5?', isRead: true),
      );
      await repo.insert(
        textMessage(
          'bob',
          'a1',
          at: at.add(const Duration(minutes: 1)),
          body: 'helo',
          outgoing: true,
        ),
      );
      await seed?.call();
    });
    final chat = ChatService(
      peers: PeerRepository(db),
      messages: repo,
      transport: transport,
      filesDir: () async => dir.path,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chatServiceProvider.overrideWithValue(chat),
          // Hive writes started in the test's fake time never finish, and
          // closing the box would wait for them.
          reactionCountStoreProvider.overrideWithValue(MemoryReactionCounts()),
          connectionServiceProvider.overrideWithValue(
            ConnectionService(LanConnectionService(), audio: FakeAudio()),
          ),
        ],
        child: MaterialApp(
          theme: AirChatTheme.light(),
          home: const ChatView(peerId: 'bob'),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> select(WidgetTester tester, String text) async {
    await tester.longPress(find.text(text));
    await tester.pump();
  }

  testWidgets('reply: the quote shows in the composer and the bubble', (
    tester,
  ) async {
    await pumpChat(tester);
    await select(tester, 'Library at 5?');
    await tester.tap(find.byTooltip('Reply'));
    await tester.pump();
    expect(find.text('Replying to Bob'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Yes!');
    await tester.pump(); // the switch to the send button starts here
    await tester.pump(Durations.medium2); // and animates in
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);

    expect(find.text('Replying to Bob'), findsNothing);
    final sent = await tester.runAsync(
      () => repo.search('Yes!', peerId: 'bob'),
    );
    expect(sent!.single.replyToId, 'q1');
    // The quote inside the new bubble repeats the original text.
    expect(find.text('Library at 5?'), findsNWidgets(2));
    await unmount(tester);
  });

  testWidgets('formatted text shows styled, without its markers', (
    tester,
  ) async {
    await pumpChat(
      tester,
      seed: () => repo.insert(
        textMessage(
          'bob',
          'f1',
          at: DateTime(2026, 12, 13, 10, 3),
          body: 'Bring *snacks* please',
        ),
      ),
    );
    final bubble = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == 'Bring snacks please',
    );
    expect(bubble, findsOneWidget);
    final span = tester.widget<RichText>(bubble).text as TextSpan;
    final bold = [
      for (final s
          in span.children!.first is TextSpan
              ? (span.children!.first as TextSpan).children ?? const []
              : const <InlineSpan>[])
        s,
    ].cast<TextSpan>().firstWhere((s) => s.text == 'snacks');
    expect(bold.style!.fontWeight, FontWeight.w700);
    await unmount(tester);
  });

  testWidgets('Ctrl+B bolds the selected text in the field (desktop)', (
    tester,
  ) async {
    await pumpChat(tester);
    final field = find.byType(TextField);
    await tester.enterText(field, 'say hello');
    final controller = tester.widget<TextField>(field).controller!;
    controller.selection = const TextSelection(baseOffset: 4, extentOffset: 9);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, 'say *hello*');
    await unmount(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the first message of a day sits at its side, not centred', (
    tester,
  ) async {
    await pumpChat(tester);
    // 'Library at 5?' is the oldest message, so it carries the day header.
    // Theirs: against the left edge. Ours ('helo'): against the right.
    expect(tester.getTopLeft(find.text('Library at 5?')).dx, lessThan(60));
    // The bubble, not the text: the time sits between text and edge.
    final bubble = find.ancestor(
      of: find.text('helo'),
      matching: find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
      ),
    );
    expect(tester.getTopRight(bubble).dx, greaterThan(440));
    await unmount(tester);
  });

  testWidgets('the chat keeps its voice-note player alive', (tester) async {
    await pumpChat(tester);
    // No voice note is on screen, yet the player lives: notes that scroll
    // out of view keep playing because the chat, not the bubble, holds it.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatView)),
    );
    expect(container.read(voicePlaybackProvider('bob').exists), isTrue);
    await unmount(tester);
  });

  testWidgets('swipe right past the mark replies; a short swipe does not', (
    tester,
  ) async {
    await pumpChat(tester);
    await tester.drag(find.text('Library at 5?'), const Offset(40, 0));
    await tester.pump(Durations.medium2);
    expect(find.text('Replying to Bob'), findsNothing);

    await tester.drag(find.text('Library at 5?'), const Offset(120, 0));
    await tester.pump(); // the spring-back starts on this frame
    await tester.pump(Durations.medium2);
    expect(find.text('Replying to Bob'), findsOneWidget);
    // It springs back to its place (.first: the reply preview repeats it).
    expect(
      tester.getTopLeft(find.text('Library at 5?').first).dx,
      lessThan(60),
    );

    // Own messages too.
    await tester.drag(find.text('helo'), const Offset(120, 0));
    await tester.pump(Durations.medium2);
    expect(find.text('Replying to yourself'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a mouse drag or a swipe while selecting does not reply', (
    tester,
  ) async {
    await pumpChat(tester);
    await tester.drag(
      find.text('Library at 5?'),
      const Offset(120, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(Durations.medium2);
    expect(find.text('Replying to Bob'), findsNothing);

    await select(tester, 'helo');
    await tester.drag(find.text('Library at 5?'), const Offset(120, 0));
    await tester.pump(Durations.medium2);
    expect(find.text('Replying to Bob'), findsNothing);
    await unmount(tester);
  });

  testWidgets('edit: own text only, saved with an "edited" mark', (
    tester,
  ) async {
    await pumpChat(tester);
    await select(tester, 'Library at 5?');
    expect(find.byTooltip('Edit'), findsNothing, reason: 'not ours');
    await tester.tap(find.byTooltip('Cancel selection'));
    await tester.pump();

    await select(tester, 'helo');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pump();
    expect(find.text('Editing message'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    await tester.pump(Durations.medium2);
    await tester.tap(find.byTooltip('Save'));
    await settle(tester);

    expect(find.text('hello'), findsOneWidget);
    expect(find.textContaining('edited'), findsOneWidget);
    expect(transport.sentActions.single.$2['type'], 'edit');
    await unmount(tester);
  });

  testWidgets('long press shows the reaction bar; chips toggle', (
    tester,
  ) async {
    await pumpChat(tester);
    await select(tester, 'helo');
    await tester.pump(Durations.long2); // the bar pops in
    expect(find.byType(ReactionBar), findsOneWidget);

    await tester.tap(find.byTooltip('React ❤️'));
    await settle(tester);
    await tester.pump(Durations.long2);
    expect(find.byType(ReactionBar), findsNothing);
    expect(find.text('❤️'), findsOneWidget); // the chip
    expect(transport.sentActions.last.$2['emoji'], '❤️');
    // Used once: it leads the bar now.
    await select(tester, 'helo');
    await tester.pump(Durations.long2);
    final bar = tester.widget<ReactionBar>(find.byType(ReactionBar));
    expect(bar.current, '❤️');
    expect(find.byTooltip('Remove ❤️'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel selection'));
    await tester.pump(Durations.long2);

    // Tapping your own chip takes it back.
    await tester.tap(find.text('❤️'));
    await settle(tester);
    expect(find.text('❤️'), findsNothing);
    expect(transport.sentActions.last.$2['emoji'], '');

    // Tapping theirs reacts the same: one chip counting 2.
    await tester.runAsync(
      () => repo.setReaction('bob', 'q1', mine: false, emoji: '😂'),
    );
    await settle(tester);
    await tester.pump(Durations.long2); // the new chip pops in
    await tester.tap(find.text('😂'));
    await settle(tester);
    expect(find.text('2'), findsOneWidget);
    expect(transport.sentActions.last.$2['emoji'], '😂');
    await unmount(tester);
  });

  testWidgets('selecting a second message hides the bar', (tester) async {
    await pumpChat(tester);
    await select(tester, 'helo');
    await tester.pump(Durations.long2);
    expect(find.byType(ReactionBar), findsOneWidget);
    await tester.tap(find.text('Library at 5?'));
    await tester.pump();
    expect(find.byType(ReactionBar), findsNothing);
    await unmount(tester);
  });

  testWidgets('"More reactions" opens the full emoji picker', (tester) async {
    await pumpChat(tester);
    await select(tester, 'helo');
    await tester.pump(Durations.long2);
    final more = tester.getRect(find.byTooltip('More reactions'));
    await tester.tap(find.byTooltip('More reactions'));
    await tester.pumpAndSettle();
    expect(find.byType(EmojiPanel), findsOneWidget);
    // On desktop: a panel beside the button, not a bottom sheet.
    expect(find.byType(BottomSheet), findsNothing);
    final panel = tester.getRect(find.byType(EmojiPanel));
    expect(panel.bottom, lessThanOrEqualTo(more.top));
    expect(panel.right, moreOrLessEquals(more.right), reason: 'right half');
    await tester.tapAt(const Offset(250, 880)); // outside the panel
    await tester.pumpAndSettle();
    expect(find.byType(EmojiPanel), findsNothing);
    await unmount(tester);
  });

  testWidgets('only messages that arrive while open slide in', (tester) async {
    await pumpChat(tester);
    // Includes items still at zero height, which count as offstage.
    Finder sliding(String text) => find.ancestor(
      of: find.text(text, skipOffstage: false),
      matching: find.byType(SizeTransition, skipOffstage: false),
    );
    // The chat as it opened: still.
    expect(sliding('helo'), findsNothing);

    await tester.runAsync(
      () => repo.insert(
        textMessage(
          'bob',
          'new1',
          // After every other message: it lands at the bottom.
          at: DateTime(2026, 12, 13, 23),
          body: 'just now',
          isRead: true,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Durations.short2));
    await tester.pump();
    expect(sliding('just now'), findsOneWidget);
    expect(sliding('helo'), findsNothing);

    // Once in, an ordinary item again.
    await tester.pump(Durations.medium4);
    await tester.pump();
    expect(sliding('just now'), findsNothing);
    expect(find.text('just now'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a message of only emoji is shown large', (tester) async {
    await pumpChat(tester);
    await tester.runAsync(
      () => repo.insert(
        textMessage(
          'bob',
          'e1',
          at: DateTime(2026, 12, 13, 11),
          body: '🔥',
          isRead: true,
        ),
      ),
    );
    await settle(tester);
    expect(tester.widget<Text>(find.text('🔥')).style?.fontSize, 52);
    // Normal text is drawn as a formatted span.
    final helo = tester.widget<Text>(find.text('helo'));
    expect((helo.style ?? helo.textSpan!.style)?.fontSize, lessThan(20));
    await unmount(tester);
  });

  testWidgets('the emoji button opens the panel; Esc closes it', (
    tester,
  ) async {
    await pumpChat(tester);
    await tester.tap(find.byTooltip('Emoji'));
    await tester.pumpAndSettle();
    expect(find.byType(EmojiPanel), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EmojiPanel), findsNothing);
    await unmount(tester);
  });

  testWidgets('a GIF from the keyboard is sent at once and marked GIF', (
    tester,
  ) async {
    await pumpChat(tester);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    // GIF89a header: enough for the file; the picture itself fails to
    // decode and shows the placeholder.
    final gif = Uint8List.fromList('GIF89a'.codeUnits);
    await tester.runAsync(() async {
      field.insertContent(
        KeyboardInsertedContent(
          mimeType: 'image/gif',
          uri: 'content://keyboard/1',
          data: gif,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    expect(find.text('GIF'), findsOneWidget);
    final rows = await tester.runAsync(() => db.select(db.messages).get());
    final gifRow = rows!.singleWhere((m) => m.kind == MessageKind.image);
    expect(gifRow.fileName, endsWith('.gif'));
    expect(gifRow.outgoing, isTrue);

    // Something the field doesn't accept is refused with a message.
    field.insertContent(
      const KeyboardInsertedContent(mimeType: 'image/gif', uri: 'x'),
    );
    await tester.pump();
    expect(find.text("Couldn't read that from the keyboard"), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
    // The bubble started reading the GIF; let that finish, or the file is
    // still open when the test folder is deleted (Windows).
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    imageCache.clear();
  });

  testWidgets('a keyboard sticker is sent as a sticker, without a bubble', (
    tester,
  ) async {
    await pumpChat(tester);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    await tester.runAsync(() async {
      field.insertContent(
        KeyboardInsertedContent(
          mimeType: 'image/webp',
          uri: 'content://keyboard/2',
          data: Uint8List.fromList([1, 2, 3]),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    final rows = await tester.runAsync(() => db.select(db.messages).get());
    final row = rows!.singleWhere((m) => m.kind == MessageKind.sticker);
    expect(row.fileName, endsWith('.webp'));
    final label = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Sticker',
    );
    expect(label, findsOneWidget);
    // No bubble colour behind it.
    expect(
      find.ancestor(
        of: label,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).borderRadius is BorderRadius &&
              (w.decoration as BoxDecoration).color != null &&
              (w.decoration as BoxDecoration).color!.a > 0 &&
              ((w.decoration as BoxDecoration).borderRadius! as BorderRadius)
                      .bottomRight !=
                  ((w.decoration as BoxDecoration).borderRadius!
                          as BorderRadius)
                      .bottomLeft,
        ),
      ),
      findsNothing,
    );
    await unmount(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    imageCache.clear();
  });

  testWidgets('react, then delete for everyone', (tester) async {
    await pumpChat(tester);
    await select(tester, 'helo');
    await tester.pump(Durations.long2);
    await tester.tap(find.byTooltip('React 🙏'));
    await settle(tester);
    await tester.pump(Durations.long2);
    expect(find.text('🙏'), findsOneWidget);

    await select(tester, 'helo');
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete for everyone'));
    await settle(tester);
    expect(find.text('This message was deleted'), findsOneWidget);
    expect(find.text('helo'), findsNothing);
    expect(
      [for (final a in transport.sentActions) a.$2['type']],
      ['reaction', 'delete'],
    );
    await unmount(tester);
  });

  testWidgets('their messages can only be deleted for me', (tester) async {
    await pumpChat(tester);
    await select(tester, 'Library at 5?');
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete for everyone'), findsNothing);
    expect(find.text('Delete for me'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  /// ⋮ → Search.
  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
  }

  testWidgets('the header has calls and ⋮ only; info and search are in ⋮', (
    tester,
  ) async {
    await pumpChat(tester);
    expect(find.byTooltip('Contact info'), findsNothing);
    expect(find.byTooltip('Search'), findsNothing);
    expect(find.byTooltip('Voice call (not connected)'), findsOneWidget);

    // No side drawer to drag in from the right edge any more.
    await tester.dragFrom(const Offset(495, 400), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    for (final item in [
      'Contact info',
      'Search',
      'Media and files',
      'Security code',
      'Clear chat',
    ]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  testWidgets('the search field has a clear button, not a menu button', (
    tester,
  ) async {
    await pumpChat(tester);
    await openSearch(tester);
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(find.byTooltip('Clear search'), findsNothing);

    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Search this chat',
    );
    await tester.enterText(field, 'library');
    await tester.pump(Durations.medium2);
    await settle(tester);
    expect(find.byType(ListTile), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump(Durations.medium2);
    await settle(tester);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byTooltip('Clear search'), findsNothing);
    // Still searching: the field stays.
    expect(find.byTooltip('Close search'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a call in the chat shows its type and calls back on tap', (
    tester,
  ) async {
    await pumpChat(
      tester,
      seed: () => ChatService(
        peers: PeerRepository(db),
        messages: repo,
        transport: transport,
        filesDir: () async => dir.path,
      ).recordCall('bob', id: 'c1', outgoing: false, video: true),
    );
    expect(find.text('Missed video call'), findsOneWidget);
    await tester.tap(find.text('Missed video call'));
    await tester.pump();
    // Bob isn't connected in this test, so calling back explains why not.
    expect(find.textContaining("isn't connected"), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('search lists matches and jumps back to the chat', (
    tester,
  ) async {
    await pumpChat(tester);
    await openSearch(tester);
    final searchField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Search this chat',
    );
    await tester.enterText(searchField, 'library');
    await tester.pump(Durations.medium2);
    await settle(tester);
    expect(find.byType(ListTile), findsOneWidget);

    await tester.tap(find.byType(ListTile));
    await settle(tester);
    expect(searchField, findsNothing);
    expect(find.text('Library at 5?'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await unmount(tester);
  });

  /// Inserts [count] photos sent a second apart, after the chat's two
  /// texts.
  Future<void> addPhotos(
    int count, {
    TransferState? state,
    double? progress,
  }) async {
    final at = DateTime(2026, 12, 13, 10, 5);
    for (var i = 0; i < count; i++) {
      await repo.insert(
        MessagesCompanion.insert(
          peerId: 'bob',
          id: 'p$i',
          outgoing: true,
          kind: MessageKind.image,
          createdAt: at.add(Duration(seconds: i)),
          delivery: DeliveryStatus.sent,
          fileName: Value('photo$i.jpg'),
          transferState: Value(i == 0 ? state : null),
          transferProgress: Value(i == 0 ? progress : null),
        ),
      );
    }
  }

  Finder tiles(String label) => find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == label,
  );

  testWidgets('photos sent together show as one album', (tester) async {
    await pumpChat(tester, seed: () => addPhotos(4));
    expect(find.byType(AlbumBubble), findsOneWidget);
    expect(tiles('Photo'), findsNWidgets(4));
    expect(tiles('4 photos and videos'), findsOneWidget);
    // The 2x2 grid: two rows of two squares.
    final first = tester.getRect(tiles('Photo').at(0));
    final fourth = tester.getRect(tiles('Photo').at(3));
    expect(first.width, moreOrLessEquals(first.height, epsilon: 0.5));
    expect(fourth.top, greaterThan(first.bottom));
    expect(fourth.left, greaterThan(first.right));
    await unmount(tester);
  });

  testWidgets('each album tile is its own message to select', (tester) async {
    await pumpChat(tester, seed: () => addPhotos(3));
    await tester.longPress(tiles('Photo').at(0));
    await tester.pump();
    expect(find.widgetWithText(AppBar, '1'), findsOneWidget);
    await tester.tap(tiles('Photo').at(2));
    await tester.pump();
    expect(find.widgetWithText(AppBar, '2'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('an album still sending says how far it is', (tester) async {
    await pumpChat(
      tester,
      seed: () => addPhotos(3, state: TransferState.inProgress, progress: 0.4),
    );
    expect(find.text('Sending 2 of 3'), findsOneWidget);
    expect(find.byTooltip('Cancel the rest'), findsOneWidget);
    expect(tiles('Photo, 40%'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a big album shows three tiles and "+N" for the rest', (
    tester,
  ) async {
    await pumpChat(tester, seed: () => addPhotos(12));
    expect(find.byType(AlbumBubble), findsOneWidget);
    expect(tiles('12 photos and videos'), findsOneWidget);
    expect(tiles('Photo'), findsNWidgets(3));
    expect(tiles('9 more, show all'), findsOneWidget);
    expect(find.text('+9'), findsOneWidget);
    // Still the 2x2 grid: "+N" is the bottom-right tile.
    final first = tester.getRect(tiles('Photo').at(0));
    final more = tester.getRect(tiles('9 more, show all'));
    expect(more.top, greaterThan(first.bottom));
    expect(more.left, greaterThan(first.right));
    await unmount(tester);
  });

  testWidgets('long-pressing "+N" selects everything it hides', (tester) async {
    await pumpChat(tester, seed: () => addPhotos(12));
    await tester.longPress(tiles('9 more, show all'));
    await tester.pump();
    expect(find.widgetWithText(AppBar, '9'), findsOneWidget);
    // While selecting, tapping it again takes them all back out.
    await tester.tap(tiles('Photo').at(0));
    await tester.pump();
    expect(find.widgetWithText(AppBar, '10'), findsOneWidget);
    await tester.tap(tiles('9 more, show all'));
    await tester.pump();
    expect(find.widgetWithText(AppBar, '1'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('"+N" opens the whole album; Reply there answers in the chat', (
    tester,
  ) async {
    await pumpChat(tester, seed: () => addPhotos(12));
    await tester.tap(tiles('9 more, show all'));
    await settle(tester);
    expect(find.byType(AlbumPage), findsOneWidget);
    expect(find.textContaining('12 photos'), findsOneWidget);
    final list = find.descendant(
      of: find.byType(AlbumPage),
      matching: tiles('Photo'),
    );
    expect(list, findsWidgets);

    // Full width: each item is about as wide as the page.
    final page = tester.getRect(find.byType(AlbumPage));
    expect(tester.getRect(list.first).width, greaterThan(page.width * 0.9));

    await tester.longPress(list.first);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(AlbumPage),
        matching: find.widgetWithText(AppBar, '1'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlbumPage),
        matching: find.byTooltip('Reply'),
      ),
    );
    await settle(tester);
    expect(find.byType(AlbumPage), findsNothing);
    expect(find.textContaining('Replying to'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the album page follows deletions', (tester) async {
    await pumpChat(tester, seed: () => addPhotos(6));
    await tester.tap(tiles('3 more, show all'));
    await settle(tester);
    expect(find.textContaining('6 photos'), findsOneWidget);
    await tester.runAsync(() => repo.delete('bob', ['p5']));
    await settle(tester);
    expect(find.textContaining('5 photos'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the field, its icons and the send button are one height', (
    tester,
  ) async {
    await pumpChat(tester);
    final field = tester.getRect(find.byType(TextField));
    final mic = tester.getRect(find.byTooltip('Record a voice note'));
    final emoji = tester.getRect(find.byTooltip('Emoji'));
    final attach = tester.getRect(find.byTooltip('Attach'));
    expect(field.height, ComposerButton.size);
    expect(mic.size, const Size.square(ComposerButton.size));
    for (final r in [mic, emoji, attach]) {
      expect(r.height, ComposerButton.size);
      expect(r.bottom, field.bottom);
    }

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pumpAndSettle();
    final send = tester.getRect(find.byTooltip('Send'));
    expect(send.size, const Size.square(ComposerButton.size));
    expect(send.bottom, field.bottom);

    // More lines grow the field; the buttons stay at the bottom.
    await tester.enterText(find.byType(TextField), 'a\nb\nc');
    await tester.pumpAndSettle();
    final tall = tester.getRect(find.byType(TextField));
    expect(tall.height, greaterThan(ComposerButton.size));
    expect(tester.getRect(find.byTooltip('Send')).bottom, tall.bottom);
    expect(tester.getRect(find.byTooltip('Emoji')).bottom, tall.bottom);
    await unmount(tester);
  });

  testWidgets('the attach sheet has its tabs (no camera on desktop)', (
    tester,
  ) async {
    await pumpChat(tester);
    await tester.tap(find.byTooltip('Attach'));
    await tester.pumpAndSettle();
    for (final tab in ['Files', 'Audio', 'Recent', 'Clipboard']) {
      expect(find.text(tab), findsOneWidget);
    }
    // Gallery is open: the tab and the header.
    expect(find.text('Gallery'), findsNWidgets(2));
    expect(find.text('All photos'), findsOneWidget);
    expect(find.text('Camera'), findsNothing);
    // Nothing picked: no send bar.
    expect(find.text('Original quality'), findsNothing);
    // On desktop: a panel above the attach button, without a drag handle.
    expect(find.byType(BottomSheet), findsNothing);
    final attach = tester.getRect(find.byTooltip('Attach'));
    expect(tester.getRect(find.text('Clipboard')).bottom, lessThan(attach.top));
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Browse files on this device'), findsOneWidget);
    // No close button: tap outside to close.
    expect(find.byTooltip('Close'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);
    await unmount(tester);
  });

  group('voice notes', () {
    late FakeVoiceBackend backend;

    setUp(() {
      backend = FakeVoiceBackend();
      newVoiceRecorder = () =>
          VoiceRecorder(backend: backend, folder: () async => dir.path);
    });
    tearDown(() => newVoiceRecorder = VoiceRecorder.new);

    Future<void> record(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Record a voice note'));
      await settle(tester);
    }

    Future<List<MessageRow>> audio(WidgetTester tester) async =>
        (await tester.runAsync(
          () => (db.select(
            db.messages,
          )..where((m) => m.kind.equalsValue(MessageKind.audio))).get(),
        ))!;

    testWidgets('recording shows in the bar: pause, resume, send', (
      tester,
    ) async {
      await pumpChat(tester);
      await record(tester);
      // The field gives way to the recording; no sheet.
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget);

      await tester.tap(find.byTooltip('Pause'));
      await settle(tester);
      expect(find.text('Paused'), findsOneWidget);
      await tester.tap(find.byTooltip('Resume'));
      await settle(tester);
      expect(find.text('Recording'), findsOneWidget);
      expect(backend.calls, ['start', 'pause', 'resume']);

      await tester.tap(find.byTooltip('Send voice note'));
      await settle(tester);
      expect(find.byType(TextField), findsOneWidget);
      final sent = await audio(tester);
      expect(sent, hasLength(1));
      expect(File(sent.single.filePath!).existsSync(), isTrue);
      await unmount(tester);
    });

    testWidgets('Discard deletes the recording', (tester) async {
      await pumpChat(tester);
      await record(tester);
      final file = Directory(dir.path).listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.wav'),
      );
      await tester.tap(find.byTooltip('Discard'));
      await settle(tester);
      expect(find.byType(TextField), findsOneWidget);
      expect(file.existsSync(), isFalse);
      expect(await audio(tester), isEmpty);
      await unmount(tester);
    });

    testWidgets('on desktop Esc discards and Enter sends', (tester) async {
      await pumpChat(tester);
      await record(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.text('Recording'), findsNothing);
      expect(await audio(tester), isEmpty);

      await record(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Recording'), findsNothing);
      expect(await audio(tester), hasLength(1));
      await unmount(tester);
    });

    testWidgets('leaving the chat while recording throws it away', (
      tester,
    ) async {
      await pumpChat(tester);
      await record(tester);
      await unmount(tester);
      await tester.runAsync(() => Future<void>.delayed(Durations.short2));
      expect(
        Directory(dir.path).listSync().where((f) => f.path.endsWith('.wav')),
        isEmpty,
      );
      expect(backend.calls.last, 'stop');
    });
  });

  testWidgets('a file shared before can be picked in the sheet and sent '
      'again', (tester) async {
    final file = File('${dir.path}/notes.pdf')..writeAsBytesSync([1, 2, 3]);
    await pumpChat(
      tester,
      seed: () => repo.insert(
        MessagesCompanion.insert(
          peerId: 'bob',
          id: 'f1',
          outgoing: true,
          kind: MessageKind.file,
          createdAt: DateTime(2026, 12, 13, 10, 5),
          delivery: DeliveryStatus.sent,
          fileName: const Value('notes.pdf'),
          filePath: Value(file.path),
          fileSize: const Value(3),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Attach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recent'));
    await settle(tester);
    expect(find.text('notes.pdf'), findsWidgets);
    await tester.tap(find.text('notes.pdf').last);
    await tester.pump();
    expect(find.text('1 item'), findsOneWidget);
    expect(find.text('Original quality'), findsOneWidget);
    // Picked items count on their other tabs too.
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('1 item'), findsOneWidget);

    await tester.tap(find.byTooltip('Send').last);
    await tester.pumpAndSettle();
    expect(find.text('Original quality'), findsNothing);
    // Copying the file is real I/O.
    for (var i = 0; i < 3; i++) {
      await settle(tester);
    }
    final rows = await tester.runAsync(() => db.select(db.messages).get());
    expect(
      rows!.where((m) => m.kind == MessageKind.file && m.id != 'f1'),
      hasLength(1),
    );
    await unmount(tester);
  });

  testWidgets('the chat meets the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpChat(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await unmount(tester);
    handle.dispose();
  });
}

class MemoryReactionCounts implements ReactionCountStore {
  Map<String, int> counts = {};

  @override
  Map<String, int> read() => counts;

  @override
  void write(Map<String, int> counts) => this.counts = counts;
}
