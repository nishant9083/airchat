import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

final themeModeProvider = ChangeNotifierProvider<ThemeProvider>(
  (ref) => ThemeProvider(),
);

/// The user's light/dark/system theme choice, persisted in settings.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider() : _themeMode = _read();

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  static ThemeMode _read() {
    final stored = HiveBoxes.settingsBox.get(SettingsKeys.themeMode) as String?;
    return ThemeMode.values.firstWhere(
      (m) => m.name == stored,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    // Stored as 'light' / 'dark' / 'system', the same values v1.0 used.
    await HiveBoxes.settingsBox.put(SettingsKeys.themeMode, mode.name);
  }
}
