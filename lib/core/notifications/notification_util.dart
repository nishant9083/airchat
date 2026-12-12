import 'dart:ui';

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
        AndroidInitializationSettings('@mipmap/ic_launcher');
    final InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: DarwinInitializationSettings(),
      macOS: DarwinInitializationSettings(),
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
    // Android 13+ blocks notifications until the user grants
    // POST_NOTIFICATIONS at runtime. iOS/macOS ask during initialize().
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    _initialized = true;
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
          icon: '@mipmap/ic_launcher',
          playSound: true,
          color: Color(0xFF0072CE),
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
