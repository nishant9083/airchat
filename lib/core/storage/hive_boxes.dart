import 'package:airchat/data/models/chat_user.dart';
import 'package:hive_ce/hive.dart';

/// Names of the Hive boxes and settings keys used by the app.
///
/// Box names are part of the on-disk format: renaming one orphans existing
/// user data. See `docs/data/storage.md`.
abstract final class HiveBoxes {
  static const String settings = 'settings';
  static const String chatUsers = 'chat_users';

  static Box<dynamic> get settingsBox => Hive.box<dynamic>(settings);
  static Box<ChatUser> get chatUsersBox => Hive.box<ChatUser>(chatUsers);

  static Future<void> openAll() async {
    await Hive.openBox<dynamic>(settings);
    await Hive.openBox<ChatUser>(chatUsers);
  }
}

/// Keys stored in the [HiveBoxes.settings] box.
abstract final class SettingsKeys {
  static const String userId = 'userId';
  static const String displayName = 'displayName';
  static const String tcpPort = 'tcpPort';
  static const String themeMode = 'themeMode';
}
