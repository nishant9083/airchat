import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/shared/widgets/empty_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child, {bool still = false}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AirChatTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Scaffold(body: child),
          ),
        ),
      );

  Color circleColor(WidgetTester tester) {
    final inner = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(EmptyIcon),
            matching: find.byType(DecoratedBox),
          ),
        )
        .last;
    return (inner.decoration as BoxDecoration).color!;
  }

  testWidgets('icon in a circle of the theme colour, title and message', (
    tester,
  ) async {
    await pump(
      tester,
      const EmptyState(
        icon: Icons.forum_outlined,
        title: 'No chats yet',
        message: 'Find devices nearby.',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No chats yet'), findsOneWidget);
    expect(find.byIcon(Icons.forum_outlined), findsOneWidget);
    final scheme = AirChatTheme.light().colorScheme;
    expect(circleColor(tester), scheme.primaryContainer);
  });

  testWidgets('errors use the error colours', (tester) async {
    await pump(
      tester,
      const EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load chats',
        message: 'Try again.',
        error: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      circleColor(tester),
      AirChatTheme.light().colorScheme.errorContainer,
    );
  });

  testWidgets('an illustration replaces the icon', (tester) async {
    await pump(
      tester,
      const EmptyState(
        icon: Icons.forum_outlined,
        illustration: FlutterLogo(),
        title: 'AirChat',
        message: 'Pick a chat.',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FlutterLogo), findsOneWidget);
    expect(find.byType(EmptyIcon), findsNothing);
  });

  testWidgets('fades in, unless the system asks for less motion', (
    tester,
  ) async {
    const state = EmptyState(
      icon: Icons.forum_outlined,
      title: 'No chats yet',
      message: 'Find devices nearby.',
    );
    await pump(tester, state);
    double opacity() => tester
        .widgetList<Opacity>(find.byType(Opacity))
        .fold(1, (a, o) => a * o.opacity);
    expect(opacity(), lessThan(0.5));
    await tester.pumpAndSettle();
    expect(opacity(), 1);

    await pump(
      tester,
      const KeyedSubtree(key: Key('again'), child: state),
      still: true,
    );
    expect(find.byType(Opacity), findsNothing);
  });
}
