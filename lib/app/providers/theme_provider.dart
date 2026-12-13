import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

final themeModeProvider = ChangeNotifierProvider<ThemeProvider>(
  (ref) => ThemeProvider(),
);

/// The platform's accent colour, read once at startup (see
/// `app/theme/system_colors.dart`). Null if the platform has none.
final systemAccentProvider = Provider<Color?>((ref) => null);

/// The user's appearance choices, persisted in settings: light/dark/system
/// theme, and whether to use the system's accent colour.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider()
    : _themeMode = _readMode(),
      _useSystemColors =
          HiveBoxes.settingsBox.get(
                SettingsKeys.useSystemColors,
                defaultValue: false,
              )
              as bool;

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  bool _useSystemColors;

  /// Whether to build the colours from the system accent instead of the
  /// brand colour.
  bool get useSystemColors => _useSystemColors;

  static ThemeMode _readMode() {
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

  Future<void> setUseSystemColors(bool value) async {
    if (value == _useSystemColors) return;
    _useSystemColors = value;
    notifyListeners();
    await HiveBoxes.settingsBox.put(SettingsKeys.useSystemColors, value);
  }
}
