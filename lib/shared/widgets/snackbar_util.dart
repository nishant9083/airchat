import 'package:airchat/shared/layout/window_size.dart';
import 'package:material_ui/material_ui.dart';

/// Short messages at the bottom of the screen, styled by the theme
/// (`snackBarTheme` in `app/theme/app_theme.dart`).
abstract final class SnackbarUtil {
  /// Shows [message], replacing any snack bar already showing. On wide
  /// windows it is limited to a readable width instead of spanning the
  /// window.
  static void show(
    BuildContext context, {
    required String message,
    Color? backgroundColor,
    Duration duration = const Duration(seconds: 3),
    SnackBarAction? action,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: backgroundColor,
          duration: duration,
          action: action,
          width: context.windowSize == WindowSize.compact ? null : 480,
        ),
      );
  }
}
