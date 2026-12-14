import 'dart:io';

import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/chat/chat_view.dart';
import 'package:airchat/shared/media/voice_playback.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/chat_service_test.dart' show FakeTransport;
import '../../data/test_db.dart';
import '../../transport/connection_service_test.dart' show FakeAudio;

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
      await tester.pump();
    }
  }

  Future<void> pumpChat(WidgetTester tester) async {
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
    });
    final chat = ChatService(
      peers: PeerRepository(db),
      messages: repo,
      transport: transport,
      sentFilesDir: () async => dir.path,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chatServiceProvider.overrideWithValue(chat),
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

  testWidgets('the first message of a day sits at its side, not centred', (
    tester,
  ) async {
    await pumpChat(tester);
    // 'Library at 5?' is the oldest message, so it carries the day header.
    // Theirs: against the left edge. Ours ('helo'): against the right.
    expect(tester.getTopLeft(find.text('Library at 5?')).dx, lessThan(60));
    expect(tester.getTopRight(find.text('helo')).dx, greaterThan(440));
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

  testWidgets('react, then delete for everyone', (tester) async {
    await pumpChat(tester);
    await select(tester, 'helo');
    await tester.tap(find.byTooltip('React'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🙏'));
    await settle(tester);
    await tester.pump(Durations.long2); // the sheet closes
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

  testWidgets('search lists matches and jumps back to the chat', (
    tester,
  ) async {
    await pumpChat(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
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
