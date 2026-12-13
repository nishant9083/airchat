import 'package:airchat/core/logging/log.dart';
import 'package:dynamic_color/dynamic_color.dart' show DynamicColorPlugin;
import 'package:material_ui/material_ui.dart';

/// The platform's accent colour, if it has one: the wallpaper-based primary
/// on Android 12+, or the accent colour on Windows, macOS and Linux (GTK).
/// Null elsewhere or if the platform doesn't answer.
///
/// Only the plugin's platform calls are used: its widget helpers return the
/// framework's Material types, and the app uses `material_ui`'s.
Future<Color?> loadSystemAccent() async {
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette != null) return Color(palette.primary.get(40));
    return await DynamicColorPlugin.getAccentColor();
  } catch (e) {
    log('No system accent colour: $e');
    return null;
  }
}
