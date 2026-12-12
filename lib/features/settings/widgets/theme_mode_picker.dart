import 'package:airchat/app/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Light / dark / system theme selector, shared by the mobile and desktop
/// settings screens.
class ThemeModePicker extends ConsumerWidget {
  const ThemeModePicker({super.key});

  static const _options = [
    (ThemeMode.light, 'Light'),
    (ThemeMode.dark, 'Dark'),
    (ThemeMode.system, 'System'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeProvider = ref.watch(themeModeProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface);

    return RadioGroup<ThemeMode>(
      groupValue: themeProvider.themeMode,
      onChanged: (mode) {
        if (mode != null) themeProvider.setThemeMode(mode);
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (mode, label) in _options)
            RadioListTile<ThemeMode>(
              value: mode,
              title: Text(label, style: textStyle),
              fillColor: WidgetStatePropertyAll(colorScheme.primary),
            ),
        ],
      ),
    );
  }
}
