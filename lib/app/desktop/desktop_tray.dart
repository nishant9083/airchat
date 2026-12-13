import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// The system-tray icon on Windows, macOS and Linux.
///
/// Closing the window hides it to the tray (when [SettingsKeys.closeToTray]
/// is on, the default), so AirChat keeps receiving messages and files and
/// stays reachable by other devices. The tray menu shows the window again
/// or quits. Notifications still appear while the window is hidden, because
/// [isHidden] counts as being in the background.
///
/// See docs/platforms/desktop.md.
class DesktopTray with TrayListener, WindowListener {
  DesktopTray._();

  static DesktopTray? _instance;

  /// The tray, once [init] has run on a desktop platform.
  static DesktopTray? get instance => _instance;

  /// Whether the window is hidden in the tray.
  bool isHidden = false;

  /// Called before the process exits from the tray's Quit.
  Future<void> Function()? onQuit;

  static bool get supported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// Sets up the window and the tray icon. A no-op on phones; failures
  /// (no tray on some Linux desktops) are logged and the app runs without
  /// one, closing normally.
  static Future<void> init() async {
    if (!supported || _instance != null) return;
    final tray = DesktopTray._();
    try {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      windowManager.addListener(tray);
      await trayManager.setIcon(
        Platform.isWindows ? 'assets/icon/tray.ico' : 'assets/icon/icon.png',
      );
      if (!Platform.isLinux) await trayManager.setToolTip('AirChat');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show', label: 'Show AirChat'),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: 'Quit AirChat'),
          ],
        ),
      );
      trayManager.addListener(tray);
      _instance = tray;
    } catch (e) {
      log('Tray unavailable: $e');
      try {
        await windowManager.setPreventClose(false);
      } catch (_) {}
    }
  }

  static bool get _closeToTray =>
      HiveBoxes.settingsBox.get(SettingsKeys.closeToTray, defaultValue: true)
          as bool;

  Future<void> show() async {
    isHidden = false;
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> quit() async {
    try {
      await onQuit?.call();
    } catch (e) {
      log('Shutdown before quit failed: $e');
    }
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onWindowClose() {
    if (_closeToTray) {
      isHidden = true;
      unawaited(windowManager.hide());
    } else {
      unawaited(quit());
    }
  }

  @override
  void onWindowFocus() => isHidden = false;

  @override
  void onTrayIconMouseDown() => unawaited(show());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(show());
      case 'quit':
        unawaited(quit());
    }
  }
}
