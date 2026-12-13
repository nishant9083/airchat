import 'package:airchat/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Starts the real app on a device and walks the main screens: real
/// storage, keystore, network and plugins. Run with
/// `flutter test integration_test -d <device>`; see
/// docs/architecture/project-structure.md.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Pumps frames until [finder] matches. Not pumpAndSettle: discovery
  /// and keepalive timers never settle.
  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
    throw TestFailure('Timed out waiting for $finder');
  }

  testWidgets('starts, gets past the welcome flow, opens every tab', (
    tester,
  ) async {
    await app.main();
    final welcome = find.text('Get started');
    final chats = find.text('Chats');
    await pumpUntil(
      tester,
      find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'Get started' || w.data == 'Chats'),
      ),
    );

    if (welcome.evaluate().isNotEmpty) {
      await tester.tap(welcome);
      await pumpUntil(tester, find.byType(TextFormField));
      await tester.enterText(find.byType(TextFormField), 'Smoke test');
      await tester.tap(find.text('Continue'));
      await pumpUntil(tester, find.text('Not now'));
      await tester.tap(find.text('Not now'));
    }

    await pumpUntil(tester, chats);
    for (final tab in ['Nearby', 'Calls', 'Chats']) {
      await tester.tap(find.text(tab).last);
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Chats'), findsWidgets);

    // Settings open and show this device's details.
    await tester.tap(find.byTooltip('Settings').first);
    await pumpUntil(tester, find.text('This device'));
  });
}
