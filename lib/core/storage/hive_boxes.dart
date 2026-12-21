import 'package:airchat/data/legacy/chat_user.dart';
import 'package:hive_ce/hive.dart';

/// Names of the Hive boxes and settings keys used by the app.
///
/// Since 1.2 Hive holds only settings; chat history lives in the SQLite
/// database (`data/db/`). The v1 `chat_users` box is read once by the
/// importer and then left on disk as a backup.
///
/// Box names are part of the on-disk format: renaming one orphans existing
/// user data. See `docs/data/storage.md`.
abstract final class HiveBoxes {
  static const String settings = 'settings';
  static const String chatUsers = 'chat_users';

  static Box<dynamic> get settingsBox => Hive.box<dynamic>(settings);

  /// Opens the v1 chat history box, for the one-time import.
  static Future<Box<ChatUser>> openChatUsers() =>
      Hive.openBox<ChatUser>(chatUsers);
}

/// Keys stored in the [HiveBoxes.settings] box.
abstract final class SettingsKeys {
  static const String userId = 'userId';
  static const String displayName = 'displayName';
  static const String tcpPort = 'tcpPort';
  static const String themeMode = 'themeMode';

  /// Use the platform's accent colour instead of the brand colour (bool,
  /// default false).
  static const String useSystemColors = 'useSystemColors';

  /// The chat background: an id from `ChatWallpapers` (String, default
  /// 'doodles').
  static const String chatWallpaper = 'chatWallpaper';

  /// File name of the photo chosen as chat background, in the app's
  /// private `wallpaper` folder (String). Only the name, since the folder's
  /// path can change (iPhone app updates).
  static const String chatWallpaperPhoto = 'chatWallpaperPhoto';

  /// Show a notification for new messages while the app is in the
  /// background (bool, default true).
  static const String messageNotifications = 'messageNotifications';

  /// Desktop: closing the window keeps AirChat running in the system tray
  /// (bool, default true).
  static const String closeToTray = 'closeToTray';

  /// Phones: ring with the system's call screen (CallKit on iOS, full-screen
  /// incoming call on Android) while AirChat is in the background (bool,
  /// default true).
  static const String systemCallScreen = 'systemCallScreen';

  /// Android: keep running in the background with an ongoing notification
  /// (a foreground service), so other devices can still reach this one
  /// (bool, default true).
  static const String stayReachable = 'stayReachable';

  /// Look for contacts that can't be reached by probing the address blocks
  /// they were last seen in (bool, default true).
  static const String searchKnownRanges = 'searchKnownRanges';

  /// The app version (e.g. `2.0.0`) whose "what's new" was last shown, or
  /// that was installed fresh. Missing on installs from before 2.0.
  static const String lastSeenVersion = 'lastSeenVersion';

  /// Phones: received photos and videos show in the gallery (Android) or
  /// are saved to Photos (iPhone) (bool, default true).
  static const String showMediaInGallery = 'showMediaInGallery';

  /// How often this user reacted with each emoji (Map of emoji to count),
  /// to order the quick-reaction bar.
  static const String reactionCounts = 'reactionCounts';

  /// True once v1 chat history has been copied into the database.
  static const String historyImported = 'historyImported';

  /// Base64 seed of this install's Ed25519 identity key, from builds that
  /// kept it here. Moved to the platform keystore on start
  /// (`IdentityStore`); only stays here when no keystore works. Secret.
  static const String identitySeed = 'identitySeed';
}
