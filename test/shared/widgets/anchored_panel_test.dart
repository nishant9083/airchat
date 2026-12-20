import 'package:airchat/shared/widgets/anchored_panel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AnchoredPanelLayout', () {
    const window = Size(1000, 800);
    const preferred = Size(300, 400);

    Rect place(Rect anchor, {Size size = preferred}) {
      final layout = AnchoredPanelLayout(anchor: anchor, preferred: size);
      final child = layout
          .getConstraintsForChild(BoxConstraints.loose(window))
          .biggest;
      return layout.getPositionForChild(window, child) & child;
    }

    test('above the anchor when it fits, left edges lined up', () {
      final r = place(const Rect.fromLTWH(100, 700, 48, 48));
      expect(r.size, preferred);
      expect(r.left, 100);
      expect(r.bottom, 700 - AnchoredPanelLayout.gap);
    });

    test('right edges lined up in the right half of the window', () {
      final r = place(const Rect.fromLTWH(900, 700, 48, 48));
      expect(r.right, 948);
    });

    test('below when there is no room above', () {
      final r = place(const Rect.fromLTWH(100, 40, 48, 48));
      expect(r.top, 88 + AnchoredPanelLayout.gap);
      expect(r.height, preferred.height);
    });

    test('shrinks to the side with more room when it fits neither', () {
      final r = place(const Rect.fromLTWH(100, 300, 48, 48));
      // 300 above, less the gap and margin; 452 below, less the same.
      expect(r.top, 348 + AnchoredPanelLayout.gap);
      expect(r.height, preferred.height);
      final tall = place(
        const Rect.fromLTWH(100, 300, 48, 48),
        size: const Size(300, 700),
      );
      expect(tall.top, 348 + AnchoredPanelLayout.gap);
      expect(tall.bottom, 800 - AnchoredPanelLayout.margin);
    });

    test('kept inside the window', () {
      final r = place(const Rect.fromLTWH(-20, 700, 48, 48));
      expect(r.left, AnchoredPanelLayout.margin);
      final narrow = place(
        const Rect.fromLTWH(100, 700, 48, 48),
        size: const Size(2000, 400),
      );
      expect(narrow.width, 1000 - 2 * AnchoredPanelLayout.margin);
    });
  });

  group('showAnchoredPanel', () {
    Future<void> pump(WidgetTester tester, ValueChanged<String?> result) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: Builder(
                builder: (anchor) => TextButton(
                  onPressed: () async => result(
                    await showAnchoredPanel<String>(
                      anchor: anchor,
                      size: const Size(200, 150),
                      builder: (context) => Center(
                        child: TextButton(
                          onPressed: () => Navigator.pop(context, 'picked'),
                          child: const Text('pick'),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens above its anchor and completes with the choice', (
      tester,
    ) async {
      String? result;
      await pump(tester, (r) => result = r);
      final open = tester.getRect(find.text('open'));
      final panel = tester.getRect(
        find
            .ancestor(of: find.text('pick'), matching: find.byType(Material))
            .last,
      );
      expect(panel.size, const Size(200, 150));
      expect(panel.bottom, lessThan(open.top));
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      expect(result, 'picked');
      expect(find.text('pick'), findsNothing);
    });

    testWidgets('Esc closes it', (tester) async {
      var done = false;
      await pump(tester, (_) => done = true);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('pick'), findsNothing);
      expect(done, isTrue);
    });

    testWidgets('a click outside closes it', (tester) async {
      String? result = 'unset';
      await pump(tester, (r) => result = r);
      await tester.tapAt(const Offset(700, 50));
      await tester.pumpAndSettle();
      expect(find.text('pick'), findsNothing);
      expect(result, isNull);
    });
  });
}
