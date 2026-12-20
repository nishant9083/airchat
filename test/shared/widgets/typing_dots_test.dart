import 'package:airchat/shared/widgets/typing_dots.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  List<double> lifts(WidgetTester tester) => [
    for (final t in tester.widgetList<Transform>(
      find.descendant(
        of: find.byType(TypingDots),
        matching: find.byType(Transform),
      ),
    ))
      t.transform.getTranslation().y,
  ];

  Future<void> pump(WidgetTester tester, {bool still = false}) =>
      tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: const Center(child: TypingDots(color: Colors.blue)),
          ),
        ),
      );

  testWidgets('three dots take turns rising', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 200));
    final first = lifts(tester);
    expect(first, hasLength(3));
    // Not all at the same height: they move in turn.
    expect(first.toSet().length, greaterThan(1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(lifts(tester), isNot(first));
  });

  testWidgets('still when the system asks for less motion', (tester) async {
    await pump(tester, still: true);
    final before = lifts(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(lifts(tester), before);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('screen readers skip the dots', (tester) async {
    await pump(tester);
    expect(
      find.descendant(
        of: find.byType(TypingDots),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
  });
}
