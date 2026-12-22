import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/notifications/message_threads.dart';
import 'package:airchat/core/notifications/windows_toast_activator.dart';
import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path/path.dart' as p;

/// What a tapped notification opens. Carried in the notification's payload
/// as `chat=<peerId>` or `call=<peerId>`; anything else (or none) just
/// brings AirChat to the front.
class NotificationTarget {
  const NotificationTarget.open() : kind = NotificationKind.open, peerId = null;
  const NotificationTarget.chat(String this.peerId)
    : kind = NotificationKind.chat;
  const NotificationTarget.call(String this.peerId)
    : kind = NotificationKind.call;

  final NotificationKind kind;
  final String? peerId;

  String? get payload => switch (kind) {
    NotificationKind.open => null,
    NotificationKind.chat => 'chat=$peerId',
    NotificationKind.call => 'call=$peerId',
  };

  static NotificationTarget parse(String? payload) {
    if (payload == null) return const NotificationTarget.open();
    final eq = payload.indexOf('=');
    if (eq <= 0 || eq == payload.length - 1) {
      return const NotificationTarget.open();
    }
    final peerId = payload.substring(eq + 1);
    return switch (payload.substring(0, eq)) {
      'chat' => NotificationTarget.chat(peerId),
      'call' => NotificationTarget.call(peerId),
      _ => const NotificationTarget.open(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationTarget &&
      other.kind == kind &&
      other.peerId == peerId;

  @override
  int get hashCode => Object.hash(kind, peerId);

  @override
  String toString() => 'NotificationTarget(${kind.name}, $peerId)';
}

enum NotificationKind { open, chat, call }

class NotificationUtil {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  /// Stable GUID identifying AirChat to the Windows notification system.
  /// It must never change, or Windows treats the app as a new one. It is
  /// also the toast activator's COM class id (`msix_config.toast_activator`
  /// and [WindowsToastActivator]).
  static const String windowsGuid = '6f1c2b0e-3a8d-4c5e-9b7a-2d4e8f1a6c3b';

  /// Tapped notifications not yet handled. Taps can arrive before the UI is
  /// up (a tap that launched the app), so they wait here until
  /// `NotificationTapListener` takes them with [nextTap].
  static final List<NotificationTarget> _taps = [];
  static final StreamController<void> _tapped =
      StreamController<void>.broadcast();

  /// Fires when a notification is tapped; take it with [nextTap].
  static Stream<void> get tapped => _tapped.stream;

  /// The oldest tap not yet handled, or null.
  static NotificationTarget? nextTap() =>
      _taps.isEmpty ? null : _taps.removeAt(0);

  /// Records a tap; public for tests.
  static void addTap(NotificationTarget target) {
    _taps.add(target);
    _tapped.add(null);
  }

  /// Whether a notification was shown since the last [cancelAll]. Clearing
  /// is skipped otherwise: the Windows plugin's native clear can throw an
  /// uncaught C++ exception, which ends the process, and the app clears on
  /// every return to the foreground.
  static bool _shownSinceClear = false;

  /// Windows reads the toast icon from a file path, and Flutter's assets
  /// sit in `data/flutter_assets` next to the executable. A relative path
  /// shows no icon. (MSIX installs use the package logo instead.)
  static String get _windowsIconPath => p.join(
    p.dirname(Platform.resolvedExecutable),
    'data',
    'flutter_assets',
    'assets',
    'icon',
    'icon.png',
  );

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
      linux: LinuxInitializationSettings(
        defaultActionName: 'Open',
        // Resolved inside data/flutter_assets next to the executable, so it
        // works from the AppImage too. Without it notifications show none.
        defaultIcon: AssetsLinuxIcon('assets/icon/icon.png'),
      ),
      windows: WindowsInitializationSettings(
        appName: 'AirChat',
        appUserModelId: 'com.airchat.app',
        guid: windowsGuid,
        iconPath: Platform.isWindows ? _windowsIconPath : null,
      ),
    );
    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) =>
          addTap(NotificationTarget.parse(response.payload)),
    );
    _initialized = true;
    if (Platform.isWindows) {
      // So a click can start AirChat when it isn't running (zip builds;
      // MSIX declares it in its manifest).
      WindowsToastActivator.register(windowsGuid);
    } else {
      // A tap that launched the app (Android, iOS, macOS). Windows reports
      // that through onDidReceiveNotificationResponse as well, so it is
      // skipped there to avoid handling it twice.
      try {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        final response = launch?.notificationResponse;
        if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
          addTap(NotificationTarget.parse(response.payload));
        }
      } catch (e) {
        log('Reading notification launch details failed: $e');
      }
    }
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

  /// Chats with a notification showing; see [MessageThreads].
  static final MessageThreads _threads = MessageThreads();

  /// Android groups every chat's notification under this key, with a
  /// summary once two or more chats have one.
  static const String _messagesGroup = 'com.airchat.app.MESSAGES';

  static const Person _me = Person(name: 'You', key: 'me');

  /// Shows [notice] from [peerId] ([sender] is their name) in that chat's
  /// notification, which holds every message since AirChat was last
  /// opened: one notification per chat, not one per message. Tapping it
  /// opens the chat.
  static Future<void> showMessage({
    required String peerId,
    required String sender,
    required Notice notice,
  }) async {
    final (:thread, :alert) = _threads.add(
      peerId,
      sender,
      notice,
      DateTime.now(),
    );
    final person = Person(name: thread.name, key: peerId);
    final android = AndroidNotificationDetails(
      'default_channel',
      'General',
      channelDescription: 'General notifications',
      importance: Importance.max,
      priority: Priority.high,
      // White silhouette; Android tints it with [color].
      icon: '@drawable/ic_stat_airchat',
      playSound: true,
      color: Brand.blue,
      silent: !alert,
      category: AndroidNotificationCategory.message,
      groupKey: _messagesGroup,
      number: thread.count,
      when: thread.updatedAt.millisecondsSinceEpoch,
      styleInformation: MessagingStyleInformation(
        _me,
        groupConversation: false,
        messages: [
          for (final line in thread.lines)
            Message(line.text, line.time, person),
        ],
      ),
    );
    final windows = WindowsNotificationDetails(
      timestamp: thread.updatedAt,
      audio: alert ? null : WindowsNotificationAudio.silent(),
    );
    final darwin = DarwinNotificationDetails(
      threadIdentifier: peerId,
      presentSound: alert,
    );
    await _plugin.show(
      id: thread.notificationId,
      title: thread.title,
      body: thread.body,
      notificationDetails: NotificationDetails(
        android: android,
        iOS: darwin,
        macOS: darwin,
        windows: windows,
      ),
      payload: NotificationTarget.chat(peerId).payload,
    );
    _shownSinceClear = true;
    if (Platform.isAndroid) await _showSummary();
  }

  /// The Android group summary, once two or more chats have a
  /// notification (one alone needs none): collapsed, it reads
  /// "5 messages from 2 chats" and lists the newest line of each chat.
  /// Tapping it just opens AirChat.
  static Future<void> _showSummary() async {
    final chats = _threads.chats;
    if (chats.length < 2) return;
    final android = AndroidNotificationDetails(
      'default_channel',
      'General',
      channelDescription: 'General notifications',
      importance: Importance.max,
      priority: Priority.high,
      icon: '@drawable/ic_stat_airchat',
      color: Brand.blue,
      // The chat's own notification already sounded.
      silent: true,
      category: AndroidNotificationCategory.message,
      groupKey: _messagesGroup,
      setAsGroupSummary: true,
      groupAlertBehavior: GroupAlertBehavior.children,
      styleInformation: InboxStyleInformation(
        [for (final c in chats) '${c.name}: ${c.lines.last.text}'],
        contentTitle: 'AirChat',
        summaryText: _threads.summary,
      ),
    );
    await _plugin.show(
      id: MessageThreads.summaryId,
      title: 'AirChat',
      body: _threads.summary,
      notificationDetails: NotificationDetails(android: android),
    );
  }

  /// An incoming call notification (full-screen on Android); tapping it
  /// brings the call from [peerId] to the front.
  static Future<void> showIncomingCall({
    required int id,
    required String callerName,
    required String peerId,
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
      payload: NotificationTarget.call(peerId).payload,
    );
    _shownSinceClear = true;
  }

  /// Cancel a notification by id
  static Future<void> cancel(int id) async {
    await _plugin.cancel(id: id);
  }

  /// Clears AirChat's notifications, if any were shown since the last
  /// clear (see [_shownSinceClear]).
  static Future<void> cancelAll() async {
    // The chats start afresh: the next message shows only itself.
    _threads.clear();
    if (!_initialized || !_shownSinceClear) return;
    _shownSinceClear = false;
    try {
      await _plugin.cancelAll();
    } catch (e) {
      log('Clearing notifications failed: $e');
    }
  }
}
