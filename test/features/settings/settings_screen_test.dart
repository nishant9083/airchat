import 'dart:io';

import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/settings/settings_screen.dart';
import 'package:airchat/transport/connection_log.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

import '../../transport/connection_service_test.dart' show FakeAudio;

void main() {
  late Directory dir;
  late ConnectionService connection;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airchat_settings_');
    Hive.init(dir.path);
    final box = await Hive.openBox<dynamic>(HiveBoxes.settings);
    await box.put(SettingsKeys.displayName, 'Asha');
    connection = ConnectionService(LanConnectionService(), audio: FakeAudio());
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<GoRouter> pumpSettings(
    WidgetTester tester,
    Size size, {
    String at = AppRoutes.settings,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = createRouter(initialLocation: at);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [connectionServiceProvider.overrideWithValue(connection)],
        child: MaterialApp.router(
          theme: AirChatTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  /// Taps on the real clock, so Hive's file writes finish (they never do
  /// under the test's fake clock).
  Future<void> realTap(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  const phone = Size(400, 800);
  const desktop = Size(1280, 800);

  testWidgets('the main page shows the profile card and every section', (
    tester,
  ) async {
    await pumpSettings(tester, phone);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.byTooltip('My QR code'), findsOneWidget);
    for (final s in SettingsSection.values.where(
      (s) => s != SettingsSection.profile,
    )) {
      expect(find.text(s.title), findsOneWidget, reason: s.name);
    }
    // No options on the main page itself.
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('on a phone each section opens as its own page and back '
      'returns to the list', (tester) async {
    final router = await pumpSettings(tester, phone);

    await tester.tap(find.text('Notifications and calls'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/settings/notifications',
    );
    expect(find.text('Message notifications'), findsOneWidget);
    expect(find.text('Storage and media'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Storage and media'), findsOneWidget);

    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Profile'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Asha'), findsOneWidget);
  });

  testWidgets('a switch saves its setting', (tester) async {
    await pumpSettings(tester, phone, at: '/settings/notifications');
    final box = HiveBoxes.settingsBox;
    expect(box.get(SettingsKeys.messageNotifications), isNull);

    await realTap(tester, find.text('Message notifications'));
    expect(box.get(SettingsKeys.messageNotifications), isFalse);
  });

  testWidgets('saving a new name updates the profile card', (tester) async {
    await pumpSettings(tester, phone);
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Asha K');
    await tester.pump();
    await realTap(tester, find.byTooltip('Save name'));
    expect(HiveBoxes.settingsBox.get(SettingsKeys.displayName), 'Asha K');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Asha K'), findsOneWidget);
  });

  testWidgets('the connection section says whether this device can be '
      'reached, and opens the log', (tester) async {
    connection.lan
      ..tcpPort = 40402
      ..serverStatus.value = ServerStatus.notResponding;
    connection.connectionLog.add(
      ConnectionEvent.failed,
      'Could not reach Bob at 192.168.0.116:40402 (No route to host)',
      peerId: 'bob',
    );
    await pumpSettings(tester, phone, at: '/settings/connection');
    expect(find.text('Receiving connections'), findsOneWidget);
    expect(find.textContaining('Not answering'), findsOneWidget);

    await tester.tap(find.text('Connection log'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not reach Bob'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing yet'), findsOneWidget);
  });

  testWidgets('an unknown section goes to the main page', (tester) async {
    final router = await pumpSettings(tester, phone, at: '/settings/nope');
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/settings',
    );
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('on a wide window the list and the section sit side by side; '
      'choosing a section does not open a page', (tester) async {
    final router = await pumpSettings(tester, desktop);
    // Appearance is open by default.
    expect(find.text('Light'), findsOneWidget);

    await tester.tap(find.text('Storage and media'));
    await tester.pumpAndSettle();
    expect(find.text('Media folder'), findsOneWidget);
    expect(find.text('Light'), findsNothing);
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/settings',
    );
    // The list is still there.
    expect(find.text('Connection'), findsOneWidget);
  });

  testWidgets('a section route on a wide window selects that section', (
    tester,
  ) async {
    await pumpSettings(tester, desktop, at: '/settings/help');
    expect(find.text('About AirChat and licences'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
  });

  for (final (label, size) in [('phone', phone), ('wide', desktop)]) {
    testWidgets('meets the accessibility guidelines ($label)', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSettings(tester, size);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }
}
