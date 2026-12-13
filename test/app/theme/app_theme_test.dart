import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/app/theme/chat_colors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG contrast ratio between two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // The brand colour plus accents a user's wallpaper might produce.
  const seeds = {
    'brand': AirChatTheme.brandSeed,
    'red': Color(0xFFD32F2F),
    'yellow': Color(0xFFFFEB3B),
    'green': Color(0xFF2E7D32),
    'pink': Color(0xFFFF80AB),
    'grey': Color(0xFF9E9E9E),
  };

  for (final MapEntry(key: name, value: seed) in seeds.entries) {
    for (final dark in [false, true]) {
      final label = '$name ${dark ? 'dark' : 'light'}';
      final theme = dark
          ? AirChatTheme.dark(seed: seed)
          : AirChatTheme.light(seed: seed);

      test('$label: Material 3, bundled font, brightness', () {
        expect(theme.useMaterial3, isTrue);
        expect(theme.textTheme.bodyMedium?.fontFamily, AirChatTheme.fontFamily);
        expect(
          theme.colorScheme.brightness,
          dark ? Brightness.dark : Brightness.light,
        );
      });

      test('$label: chat text is readable (WCAG AA)', () {
        final chat = theme.extension<ChatColors>()!;
        final surface = theme.colorScheme.surface;
        expect(
          contrast(chat.onOutgoingBubble, chat.outgoingBubble),
          greaterThanOrEqualTo(4.5),
          reason: 'outgoing bubble',
        );
        expect(
          contrast(chat.onIncomingBubble, chat.incomingBubble),
          greaterThanOrEqualTo(4.5),
          reason: 'incoming bubble',
        );
        // Icons and status text under bubbles: 3:1 for non-text UI.
        expect(contrast(chat.tickRead, surface), greaterThanOrEqualTo(3));
        expect(contrast(chat.tickSent, surface), greaterThanOrEqualTo(3));
        expect(contrast(chat.online, surface), greaterThanOrEqualTo(3));
        expect(contrast(chat.failed, surface), greaterThanOrEqualTo(3));
        // Outgoing and incoming bubbles look different.
        expect(chat.outgoingBubble, isNot(chat.incomingBubble));
      });
    }
  }

  test('without a seed the brand colour is used', () {
    expect(
      AirChatTheme.light().colorScheme.primary,
      AirChatTheme.light(seed: AirChatTheme.brandSeed).colorScheme.primary,
    );
  });

  test('ChatColors interpolate between themes', () {
    final a = ChatColors.from(AirChatTheme.light().colorScheme);
    final b = ChatColors.from(AirChatTheme.dark().colorScheme);
    expect(a.lerp(b, 0).outgoingBubble, a.outgoingBubble);
    expect(a.lerp(b, 1).outgoingBubble, b.outgoingBubble);
    expect(a.copyWith(failed: Colors.pink).failed, Colors.pink);
  });

  testWidgets('ChatColors.of falls back when the extension is missing', (
    tester,
  ) async {
    late ChatColors colors;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(),
        home: Builder(
          builder: (context) {
            colors = ChatColors.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(colors.outgoingBubble, ThemeData().colorScheme.primary);
  });
}
