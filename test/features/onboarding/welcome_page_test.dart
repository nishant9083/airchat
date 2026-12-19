import 'package:airchat/features/onboarding/welcome_page.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('welcome, name with validation, then notifications', (
    tester,
  ) async {
    var done = false;
    var asked = false;
    String? saved;
    await pump(
      tester,
      WelcomePage(
        askNotifications: true,
        saveName: (n) async => saved = n,
        requestNotifications: () async => asked = true,
        onDone: () => done = true,
      ),
    );
    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.text('No internet or account needed'), findsOneWidget);
    await tester.ensureVisible(find.text('Get started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();

    // Empty name is refused.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '  Ana  ');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(saved, 'Ana');
    expect(find.text('Step 3 of 3'), findsOneWidget);

    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(asked, isTrue);
    expect(done, isTrue);
  });

  testWidgets('no notifications step where the system does not ask', (
    tester,
  ) async {
    var done = false;
    String? saved;
    await pump(
      tester,
      WelcomePage(
        askNotifications: false,
        saveName: (n) async => saved = n,
        onDone: () => done = true,
      ),
    );
    expect(find.text('Step 1 of 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Get started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Bo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(saved, 'Bo');
  });

  testWidgets('meets the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, const WelcomePage(askNotifications: false));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await tester.ensureVisible(find.text('Get started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
