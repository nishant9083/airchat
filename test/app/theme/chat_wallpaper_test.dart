import 'dart:io';

import 'package:airchat/app/providers/wallpaper_provider.dart';
import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/chat_wallpaper.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/settings/widgets/chat_wallpaper_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airchat_wallpaper_');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(HiveBoxes.settings);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  group('choices', () {
    test('doodles by default; unknown stored ids fall back to it', () async {
      expect(ChatWallpaperController().id, ChatWallpapers.doodles);
      await HiveBoxes.settingsBox.put(SettingsKeys.chatWallpaper, 'nope');
      expect(ChatWallpaperController().id, ChatWallpapers.doodles);
    });

    test('a choice is saved', () async {
      await ChatWallpaperController().select('tint:green');
      expect(ChatWallpaperController().id, 'tint:green');
      expect(
        HiveBoxes.settingsBox.get(SettingsKeys.chatWallpaper),
        'tint:green',
      );
    });

    test('every preset has a name; tints differ from the page', () {
      for (final dark in [false, true]) {
        final scheme =
            (dark ? AirChatTheme.dark() : AirChatTheme.light()).colorScheme;
        for (final id in ChatWallpapers.presets) {
          expect(ChatWallpapers.isKnown(id), isTrue);
          expect(ChatWallpapers.label(id), isNotEmpty);
        }
        for (final id in ChatWallpapers.tints.keys) {
          expect(ChatWallpapers.background(id, scheme), isNot(scheme.surface));
        }
        expect(
          ChatWallpapers.background(ChatWallpapers.plain, scheme),
          scheme.surface,
        );
      }
    });
  });

  test('a photo is copied in, chosen, and the old one deleted', () async {
    final folder = p.join(dir.path, 'wallpaper');
    final controller = ChatWallpaperController(folder: () async => folder);
    final first = File(p.join(dir.path, 'a.JPG'))..writeAsBytesSync([1, 2]);
    final second = File(p.join(dir.path, 'b.png'))..writeAsBytesSync([3]);

    await controller.setPhoto(first.path);
    expect(controller.id, ChatWallpapers.photo);
    final firstCopy = controller.photoPath!;
    expect(p.dirname(firstCopy), folder);
    expect(p.extension(firstCopy), '.jpg');
    expect(File(firstCopy).readAsBytesSync(), [1, 2]);

    await Future<void>.delayed(const Duration(milliseconds: 2));
    await controller.setPhoto(second.path);
    expect(File(firstCopy).existsSync(), isFalse);
    expect(File(controller.photoPath!).readAsBytesSync(), [3]);
    // The source files are left alone.
    expect(first.existsSync() && second.existsSync(), isTrue);

    // Found again after a restart, by name.
    final again = ChatWallpaperController(folder: () async => folder);
    await Future<void>.delayed(Duration.zero);
    expect(again.id, ChatWallpapers.photo);
    expect(again.photoPath, controller.photoPath);
  });

  test('their bubbles turn white on colours and photos, in light mode', () {
    bool white(String id, Brightness b) =>
        ChatWallpaperColors.whiteIncoming(id, b);
    expect(white('tint:blue', Brightness.light), isTrue);
    expect(white(ChatWallpapers.photo, Brightness.light), isTrue);
    expect(white(ChatWallpapers.doodles, Brightness.light), isFalse);
    expect(white(ChatWallpapers.plain, Brightness.light), isFalse);
    expect(white('tint:blue', Brightness.dark), isFalse);
  });

  testWidgets('ChatWallpaperColors swaps only the incoming bubble', (
    tester,
  ) async {
    late ChatColors inside;
    final theme = AirChatTheme.light();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: ChatWallpaperColors(
          id: 'tint:rose',
          child: Builder(
            builder: (context) {
              inside = ChatColors.of(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final outside = theme.extension<ChatColors>()!;
    expect(inside.incomingBubble, theme.colorScheme.surfaceContainerLowest);
    expect(inside.outgoingBubble, outside.outgoingBubble);
  });

  test('doodles are spread out, also across the tile edges', () {
    final placed = DoodlePainter.placements;
    expect(placed.length, greaterThanOrEqualTo(10));
    const tile = DoodlePainter.tile;
    for (final (i, a) in placed.indexed) {
      for (final b in placed.skip(i + 1)) {
        var dx = (a.at.dx - b.at.dx).abs();
        var dy = (a.at.dy - b.at.dy).abs();
        dx = dx < tile - dx ? dx : tile - dx;
        dy = dy < tile - dy ? dy : tile - dy;
        expect(dx * dx + dy * dy, greaterThanOrEqualTo(40 * 40));
      }
    }
  });

  testWidgets('the picker shows every choice and selects on tap', (
    tester,
  ) async {
    late ChatWallpaperController controller;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AirChatTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                controller = ref.watch(chatWallpaperProvider);
                return const ChatWallpaperPicker();
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('Doodles'), findsOneWidget);
    expect(find.text('Plain'), findsOneWidget);
    expect(find.bySemanticsLabel('Doodles background'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Plain'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(controller.id, ChatWallpapers.plain);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Plain background')),
      matchesSemantics(
        label: 'Plain background',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );

    // No photo yet: the last tile offers to choose one.
    await tester.drag(find.byType(ListView), const Offset(-800, 0));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Choose a photo'), findsOneWidget);
  });
}
