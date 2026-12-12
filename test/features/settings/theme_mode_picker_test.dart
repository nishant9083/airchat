import 'dart:io';

import 'package:airchat/app/providers/theme_provider.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/settings/widgets/theme_mode_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airchat_hive_');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(HiveBoxes.settings);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  testWidgets('selecting a mode updates the provider and is persisted', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = container.read(themeModeProvider);
    expect(provider.themeMode, ThemeMode.system);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: ThemeModePicker())),
      ),
    );
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Dark'));
    });
    await tester.pump();

    expect(provider.themeMode, ThemeMode.dark);
    expect(HiveBoxes.settingsBox.get(SettingsKeys.themeMode), 'dark');
  });

  testWidgets('reads the stored v1.0 value on start', (tester) async {
    await tester.runAsync(
      () => HiveBoxes.settingsBox.put(SettingsKeys.themeMode, 'light'),
    );
    expect(ThemeProvider().themeMode, ThemeMode.light);
  });
}
