import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Keeps AirChat's process running while it's in the background, so other
/// devices can still connect, send messages and call.
///
/// On Android this is a foreground service (type `remoteMessaging`) with
/// an ongoing notification. It also holds a Wi-Fi lock and a partial wake
/// lock, because LAN sockets go quiet when Wi-Fi sleeps. Other platforms
/// don't need one: desktops keep running in the tray, and iOS doesn't
/// allow it.
///
/// See docs/platforms/android.md.
abstract interface class KeepAlive {
  Future<void> start(String text);
  Future<void> update(String text);
  Future<void> stop();
}

/// Starts, updates and stops a [KeepAlive] to match the setting and the
/// number of connected devices. Calls are serialised and deduplicated, so
/// rapid changes never start the service twice.
class KeepAliveController {
  KeepAliveController({
    required this.keepAlive,
    required this.enabled,
    required this.connectedCount,
  });

  final KeepAlive keepAlive;

  /// Whether the user wants AirChat to stay reachable.
  final ValueListenable<bool> enabled;

  /// How many devices are connected right now.
  final ValueListenable<int> connectedCount;

  bool _running = false;
  String? _shownText;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  /// Whether the service is running, as far as this controller knows.
  bool get running => _running;

  void start() {
    enabled.addListener(_sync);
    connectedCount.addListener(_sync);
    _sync();
  }

  /// The notification's text.
  static String textFor(int connected) => switch (connected) {
    0 => 'Ready for messages and calls on this network',
    1 => 'Connected to 1 device',
    _ => 'Connected to $connected devices',
  };

  void _sync() {
    _queue = _queue.then((_) => _apply()).catchError((Object e) {
      log('[keep-alive] could not update the background service', error: e);
    });
  }

  /// Waits for queued changes; for tests.
  @visibleForTesting
  Future<void> get settled => _queue;

  Future<void> _apply() async {
    if (_disposed) return;
    final want = enabled.value;
    final text = textFor(connectedCount.value);
    if (want && !_running) {
      await keepAlive.start(text);
      _running = true;
      _shownText = text;
    } else if (!want && _running) {
      await keepAlive.stop();
      _running = false;
      _shownText = null;
    } else if (want && text != _shownText) {
      await keepAlive.update(text);
      _shownText = text;
    }
  }

  /// Stops listening. The service itself stops with the app's task.
  void dispose() {
    _disposed = true;
    enabled.removeListener(_sync);
    connectedCount.removeListener(_sync);
  }
}

/// The Android foreground service, via `flutter_foreground_task`.
class AndroidKeepAlive implements KeepAlive {
  static bool get supported => Platform.isAndroid;

  static const _title = 'AirChat is reachable';

  static bool _initialised = false;

  static void _init() {
    if (_initialised) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'airchat_background',
        channelName: 'Staying reachable',
        channelDescription:
            'Shown while AirChat keeps running in the background so other '
            'devices can reach you.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWifiLock: true,
        // Stopping when the app is swiped away is set in the manifest
        // (android:stopWithTask), not here: this option makes the plugin
        // stop the service whenever no activity is resumed, i.e. as soon
        // as the app goes to the background.
      ),
    );
    _initialised = true;
  }

  @override
  Future<void> start(String text) async {
    _init();
    if (await FlutterForegroundTask.isRunningService) {
      await update(text);
      return;
    }
    final result = await FlutterForegroundTask.startService(
      serviceId: 4201,
      serviceTypes: [ForegroundServiceTypes.remoteMessaging],
      notificationTitle: _title,
      notificationText: text,
      // The white silhouette (meta-data in AndroidManifest.xml).
      notificationIcon: const NotificationIcon(
        metaDataName: 'com.airchat.app.NOTIFICATION_ICON',
        backgroundColor: Brand.blue,
      ),
    );
    if (result is ServiceRequestFailure) throw result.error;
  }

  @override
  Future<void> update(String text) async {
    final result = await FlutterForegroundTask.updateService(
      notificationTitle: _title,
      notificationText: text,
    );
    if (result is ServiceRequestFailure) throw result.error;
  }

  @override
  Future<void> stop() async {
    final result = await FlutterForegroundTask.stopService();
    if (result is ServiceRequestFailure) throw result.error;
  }

  /// Whether Android exempts AirChat from battery optimisation.
  static Future<bool> get ignoringBatteryOptimizations =>
      FlutterForegroundTask.isIgnoringBatteryOptimizations;

  /// Opens the system's battery-optimisation list, where the user can
  /// exempt AirChat. Needs no permission (unlike asking directly).
  static Future<void> openBatterySettings() =>
      FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
}
