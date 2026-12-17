import 'dart:io';

import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/chat/chat_view.dart';
import 'package:airchat/features/home/home_shell.dart';
import 'package:airchat/features/home/widgets/chat_list.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/chat_service_test.dart' show FakeTransport;
import '../../data/test_db.dart';
import '../../transport/connection_service_test.dart' show FakeAudio;

void main() {
  late Directory dir;
  late AppDatabase db;
  late FakeTransport transport;
  late ConnectionService connection;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airchat_shell_');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(HiveBoxes.settings);
    db = openTestDatabase();
    transport = FakeTransport();
    connection = ConnectionService(LanConnectionService(), audio: FakeAudio());
  });

  tearDown(() async {
    await db.close();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> addChat(String id, String name, {int unread = 0}) async {
    final at = DateTime(2026, 12, 13, 9);
    await PeerRepository(db).recordSeen(id, displayName: name);
    await db
        .into(db.messages)
        .insert(textMessage(id, '$id-0', at: at, body: 'hello from $name'));
    for (var i = 0; i < unread; i++) {
      await db
          .into(db.messages)
          .insert(
            textMessage(
              id,
              '$id-u$i',
              at: at.add(Duration(minutes: i + 1)),
              body: 'unread $i',
            ).copyWith(isRead: const Value(false)),
          );
    }
  }

  /// Lets database queries run (on the real clock) and rebuilds, a few
  /// times, so streams that depend on each other all deliver.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(Durations.short2));
      await tester.pump();
    }
  }

  Future<void> pumpShell(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = ChatService(
      peers: PeerRepository(db),
      messages: MessageRepository(db),
      transport: transport,
      filesDir: () async => dir.path,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chatServiceProvider.overrideWithValue(chat),
          connectionServiceProvider.overrideWithValue(connection),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AirChatTheme.light(),
          home: HomeShell(onStartDiscovery: () {}, onStopDiscovery: () {}),
        ),
      ),
    );
    await settle(tester);
  }

  /// Unmounts the app so database streams close, and lets drift's cleanup
  /// timers fire inside the fake clock.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('phones get a bottom bar and an empty chat list', (tester) async {
    await pumpShell(tester, const Size(400, 800));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('No chats yet'), findsOneWidget);

    await tester.tap(find.text('Find devices'));
    await tester.pump();
    expect(find.text('No devices found yet'), findsOneWidget);
    expect(find.text('Connect by address'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the Calls tab shows voice and video calls', (tester) async {
    await tester.runAsync(() async {
      final chat = ChatService(
        peers: PeerRepository(db),
        messages: MessageRepository(db),
        transport: transport,
        filesDir: () async => dir.path,
      );
      await chat.recordCall(
        'bob',
        id: 'c1',
        outgoing: true,
        duration: '02:00',
        video: true,
        peerName: 'Bob',
      );
      await chat.recordCall(
        'carol',
        id: 'c2',
        outgoing: false,
        peerName: 'Carol',
      );
    });
    await pumpShell(tester, const Size(400, 800));
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Calls'),
      ),
    );
    await settle(tester);

    expect(find.textContaining('Video call · 02:00'), findsOneWidget);
    expect(find.textContaining('Missed voice call'), findsOneWidget);
    // Calling back uses the same type of call.
    expect(find.byTooltip('Video call Bob'), findsOneWidget);
    expect(find.byTooltip('Voice call Carol'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('tablets get a rail and one pane', (tester) async {
    await pumpShell(tester, const Size(700, 900));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.textContaining('Pick a chat'), findsNothing);
    expect(find.text('Chats'), findsWidgets);
    await unmount(tester);
  });

  testWidgets('wide windows show the list and the open chat side by side', (
    tester,
  ) async {
    await tester.runAsync(() => addChat('bob', 'Bob', unread: 2));
    await pumpShell(tester, const Size(1000, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.textContaining('Pick a chat'), findsOneWidget);

    // The tile shows the newest message and the unread count, also on the
    // Chats destination.
    expect(find.text('unread 1'), findsOneWidget);
    expect(find.text('3'), findsNWidgets(2));

    await tester.tap(find.text('Bob'));
    await settle(tester);
    expect(find.byType(ChatView), findsOneWidget);
    expect(find.text('hello from Bob'), findsOneWidget);
    expect(find.textContaining('Pick a chat'), findsNothing);

    // Opening marks it read.
    expect(find.text('3'), findsNothing);
    await unmount(tester);
  });

  /// The chat tiles' names, top to bottom.
  List<String> tileNames(WidgetTester tester) => [
    for (final t in tester.widgetList<ChatTile>(find.byType(ChatTile)))
      t.summary.peer.displayName,
  ];

  testWidgets('long-press selects chats; the top bar has their actions', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await addChat('bob', 'Bob', unread: 1);
      await addChat('carol', 'Carol');
      await addChat('dave', 'Dave');
    });
    await pumpShell(tester, const Size(400, 800));
    expect(find.byTooltip('Pin'), findsNothing);

    await tester.longPress(find.text('Bob'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '1'), findsOneWidget);
    expect(find.byTooltip('Pin'), findsOneWidget);
    expect(find.byTooltip('Delete chat'), findsOneWidget);
    expect(find.text('AirChat'), findsNothing);

    // While selecting, a tap selects instead of opening.
    await tester.tap(find.text('Carol'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '2'), findsOneWidget);
    expect(find.byTooltip('Delete chats'), findsOneWidget);
    expect(find.byType(ChatView), findsNothing);

    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Select all'), findsOneWidget);
    expect(find.text('Mark as read'), findsOneWidget);
    expect(find.text('Clear chats'), findsOneWidget);
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '3'), findsOneWidget);

    // Back ends the selection, not the app.
    final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
    // ignore: avoid_dynamic_calls
    await widgetsAppState.didPopRoute();
    await tester.pumpAndSettle();
    expect(find.text('AirChat'), findsOneWidget);
    expect(find.byTooltip('Pin'), findsNothing);
    await unmount(tester);
  });

  testWidgets('pinned chats move to the top with a pin; unpin from the bar', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await addChat('bob', 'Bob');
      await addChat('carol', 'Carol');
    });
    await pumpShell(tester, const Size(400, 800));
    final before = tileNames(tester);
    final last = before.last;

    await tester.longPress(find.text(last));
    await tester.pump();
    await tester.tap(find.byTooltip('Pin'));
    await settle(tester);
    expect(tileNames(tester).first, last);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    expect(find.byTooltip('Pin'), findsNothing);

    await tester.longPress(find.text(last));
    await tester.pump();
    expect(find.byTooltip('Unpin'), findsOneWidget);
    await tester.tap(find.byTooltip('Unpin'));
    await settle(tester);
    expect(tileNames(tester), before);
    expect(find.byIcon(Icons.push_pin), findsNothing);
    await unmount(tester);
  });

  testWidgets('deleting selected chats asks once for all of them', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await addChat('bob', 'Bob');
      await addChat('carol', 'Carol');
      await addChat('dave', 'Dave');
    });
    await pumpShell(tester, const Size(1000, 800));
    // Wide windows: the bar replaces the list's title.
    await tester.longPress(find.text('Bob'));
    await tester.pump();
    await tester.tap(find.text('Carol'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete chats'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete chats'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 chats?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle(tester);
    expect(tileNames(tester), ['Dave']);
    expect(find.byTooltip('Delete chats'), findsNothing);
    expect(find.text('Chats'), findsWidgets);
    await unmount(tester);
  });

  testWidgets('search filters the chat list', (tester) async {
    await tester.runAsync(() async {
      await addChat('bob', 'Bob');
      await addChat('carol', 'Carol');
    });
    await pumpShell(tester, const Size(400, 800));
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Carol'), findsOneWidget);

    await tester.enterText(find.byType(SearchBar), 'car');
    await tester.pump();
    expect(find.text('Bob'), findsNothing);
    expect(find.text('Carol'), findsOneWidget);

    await tester.enterText(find.byType(SearchBar), 'zed');
    await tester.pump();
    expect(find.text('No matches'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('keyboard shortcuts switch tabs, search and list them', (
    tester,
  ) async {
    await pumpShell(tester, const Size(1200, 800));
    final mod = Platform.isMacOS
        ? LogicalKeyboardKey.meta
        : LogicalKeyboardKey.control;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(mod);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(mod);
      await tester.pump();
    }

    await press(LogicalKeyboardKey.digit2);
    expect(find.text('No devices found yet'), findsOneWidget);
    await press(LogicalKeyboardKey.digit1);
    expect(find.text('No chats yet'), findsOneWidget);

    await press(LogicalKeyboardKey.keyK);
    final field = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(field.focusNode.hasFocus, isTrue);

    await press(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(find.text('Search in the open chat'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  testWidgets('home meets the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    for (final size in const [Size(400, 800), Size(1200, 800)]) {
      await pumpShell(tester, size);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await unmount(tester);
    }
    handle.dispose();
  });
}
