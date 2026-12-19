import 'dart:io';

import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationUtil {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  /// Stable GUID identifying AirChat to the Windows notification system.
  /// It must never change, or Windows treats the app as a new one.
  static const String _windowsGuid = '6f1c2b0e-3a8d-4c5e-9b7a-2d4e8f1a6c3b';

  /// Call this once in main() before runApp
  static Future<void> initialize() async {
    if (_initialized) return;
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@drawable/ic_stat_airchat');
    final InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      // Permission is asked in the welcome flow, after explaining why
      // (requestPermission below), not at every start.
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
      macOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
      linux: LinuxInitializationSettings(defaultActionName: 'Open'),
      windows: WindowsInitializationSettings(
        appName: 'AirChat',
        appUserModelId: 'com.airchat.app',
        guid: _windowsGuid,
        iconPath: 'assets/icon/icon.png',
      ),
    );
    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (details) {
        // Handle notification tap if needed
      },
    );
    _initialized = true;
  }

  /// Whether this platform asks the user before showing notifications
  /// (Android 13+, iOS, macOS). Windows and Linux don't.
  static bool get needsPermission =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  /// Asks for permission to show notifications; true if granted (or not
  /// needed). Called from the welcome flow and the settings switch.
  static Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (Platform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    if (Platform.isMacOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    return true;
  }

  /// Show a simple notification (e.g., for message)
  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'default_channel',
          'General',
          channelDescription: 'General notifications',
          importance: Importance.max,
          priority: Priority.high,
          // White silhouette; Android tints it with [color].
          icon: '@drawable/ic_stat_airchat',
          playSound: true,
          color: Brand.blue,
        );
    final WindowsNotificationDetails
    windowsDetails = WindowsNotificationDetails(
      // images: [
      //   WindowsImage(WindowsImage.getAssetUri('assets/icon/icon.png'), altText: 'icon'),
      // ],
    );
    final NotificationDetails details = NotificationDetails(
      android: androidDetails,
      windows: windowsDetails,
    );
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
      payload: payload,
    );
  }

  /// Show an incoming call notification (optionally full-screen on Android)
  static Future<void> showIncomingCall({
    required int id,
    required String callerName,
    String? payload,
  }) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'call_channel',
          'Calls',
          channelDescription: 'Incoming call notifications',
          importance: Importance.max,
          priority: Priority.high,
          ticker: 'ticker',
          fullScreenIntent: true,
        );
    final WindowsNotificationDetails windowsDetails =
        WindowsNotificationDetails(duration: WindowsNotificationDuration.long);
    final NotificationDetails details = NotificationDetails(
      android: androidDetails,
      windows: windowsDetails,
    );
    await _plugin.show(
      id: id,
      title: 'Incoming Call',
      body: 'Call from $callerName',
      notificationDetails: details,
      payload: payload,
    );
  }

  /// Cancel a notification by id
  static Future<void> cancel(int id) async {
    await _plugin.cancel(id: id);
  }

  /// Cancel all notifications
  static Future<void> cancelAll() async {
    await _plugin.cancelAll();
  }
}
