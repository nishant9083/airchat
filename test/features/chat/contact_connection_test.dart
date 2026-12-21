import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/peer_address_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/chat/widgets/contact_connection.dart';
import 'package:airchat/transport/connection_log.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/test_db.dart';
import '../../transport/connection_service_test.dart' show FakeAudio;

void main() {
  late AppDatabase db;
  late ConnectionService connection;

  setUp(() {
    db = openTestDatabase();
    connection = ConnectionService(LanConnectionService(), audio: FakeAudio());
  });

  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          connectionServiceProvider.overrideWithValue(connection),
        ],
        child: MaterialApp(
          theme: AirChatTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ContactConnection(peerId: 'bob'),
            ),
          ),
        ),
      ),
    );
    // Drift's streams answer on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  /// Drift closes its streams on a timer: let it run before the test ends.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('shows auto-connect, known addresses and recent events', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await PeerRepository(db).recordSeen('bob', displayName: 'Bob');
      await PeerAddressRepository(
        db,
      ).remember('bob', host: '192.168.1.30', port: 40402, source: 'dialed');
    });
    connection.connectionLog.add(
      ConnectionEvent.connected,
      'Connected to Bob at 192.168.1.30:40402 (v2)',
      peerId: 'bob',
    );
    await pump(tester);

    expect(find.text('Connect automatically'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    expect(find.textContaining('192.168.1.30:40402 ·'), findsOneWidget);
    expect(find.text('Try now'), findsOneWidget);
    expect(find.text('Connected to Bob at 192.168.1.30:40402 (v2)'), findsOne);
    await unmount(tester);
  });

  testWidgets('turning auto-connect off saves it', (tester) async {
    await tester.runAsync(
      () => PeerRepository(db).recordSeen('bob', displayName: 'Bob'),
    );
    await pump(tester);
    expect(find.text('None yet: saved after each connection'), findsOneWidget);

    // On the real clock, so the database write finishes.
    await tester.runAsync(() async {
      await tester.tap(find.text('Connect automatically'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    final row = await tester.runAsync(() => PeerRepository(db).find('bob'));
    expect(row!.autoConnect, isFalse);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await unmount(tester);
  });

  testWidgets('a device behind NAT says so', (tester) async {
    await tester.runAsync(
      () => PeerRepository(db).recordSeen('bob', displayName: 'Bob'),
    );
    await pump(tester);
    expect(find.text('Behind a router'), findsNothing);

    connection.lan.natPeerIds.value = {'bob'};
    await tester.pumpAndSettle();
    expect(find.text('Behind a router'), findsOneWidget);
    await unmount(tester);
  });
}
