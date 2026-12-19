import 'dart:io';

import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/share/share_page.dart';
import 'package:airchat/features/share/shared_content.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../data/chat_service_test.dart' show FakeTransport;
import '../../data/test_db.dart';
import '../../transport/connection_service_test.dart' show FakeAudio;

void main() {
  late Directory dir;
  late AppDatabase db;
  late FakeTransport transport;
  late ChatService chat;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airchat_share_');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(HiveBoxes.settings);
    db = openTestDatabase();
    transport = FakeTransport()..online.addAll({'bob', 'carol'});
    chat = ChatService(
      peers: PeerRepository(db),
      messages: MessageRepository(db),
      transport: transport,
      filesDir: () async => dir.path,
    );
  });

  tearDown(() async {
    await db.close();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> addChat(String id, String name) async {
    await PeerRepository(db).recordSeen(id, displayName: name);
    await db
        .into(db.messages)
        .insert(textMessage(id, '$id-0', at: DateTime(2026, 12, 19, 9)));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(Durations.short2));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  test('sends files, then the text, to every chat chosen', () async {
    final owned = await Directory(p.join(dir.path, 'AirChat-share-1')).create();
    final pdf = File(p.join(owned.path, 'notes.pdf'))..writeAsStringSync('x');
    final content = SharedContent(
      files: [pdf.path],
      text: 'have a look',
      ownedDir: owned.path,
    );
    await sendShared(
      chat,
      peerIds: ['bob', 'carol'],
      content: content,
      text: content.text,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(transport.sentFiles.map((f) => f.$2), ['bob', 'carol']);
    expect(transport.sentTexts.map((t) => (t.$2, t.$3)), [
      ('bob', 'have a look'),
      ('carol', 'have a look'),
    ]);
    // The share's copies are gone; each chat kept its own.
    expect(owned.existsSync(), isFalse);
  });

  testWidgets('choose two chats and send shared text', (tester) async {
    await tester.runAsync(() async {
      await addChat('bob', 'Bob');
      await addChat('carol', 'Carol');
    });
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home')),
        ),
        GoRoute(
          path: '/share',
          builder: (_, state) =>
              SharePage(content: state.extra! as SharedContent),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chatServiceProvider.overrideWithValue(chat),
          connectionServiceProvider.overrideWithValue(
            ConnectionService(LanConnectionService(), audio: FakeAudio()),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AirChatTheme.light(),
        ),
      ),
    );
    unawaitedPush(router, const SharedContent(text: 'https://example.com'));
    await settle(tester);

    expect(find.text('Send to…'), findsOneWidget);
    expect(find.text('A link'), findsOneWidget);
    final send = find.widgetWithText(FilledButton, 'Send');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.tap(find.text('Bob'));
    await tester.tap(find.text('Carol'));
    await tester.pump();
    expect(find.text('Bob, Carol'), findsOneWidget);

    // Search narrows the list; the choice stays.
    await tester.enterText(find.byType(SearchBar), 'car');
    await tester.pump();
    expect(find.text('Bob'), findsNothing);

    await tester.tap(send);
    for (var i = 0; i < 4; i++) {
      await settle(tester);
    }
    expect(transport.sentTexts.map((t) => t.$2), ['bob', 'carol']);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Sent to 2 chats'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

void unawaitedPush(GoRouter router, SharedContent content) {
  router.push('/share', extra: content).ignore();
}
