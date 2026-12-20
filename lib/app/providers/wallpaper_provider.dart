import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/chat_wallpaper.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

final chatWallpaperProvider = ChangeNotifierProvider<ChatWallpaperController>(
  (ref) => ChatWallpaperController(),
);

/// The chat background the user chose (Settings → Appearance), and the
/// photo for [ChatWallpapers.photo], kept in a private `wallpaper` folder
/// next to the database.
class ChatWallpaperController extends ChangeNotifier {
  ChatWallpaperController({Future<String> Function()? folder})
    : _folder = folder ?? _defaultFolder,
      _id = _readId() {
    final name =
        HiveBoxes.settingsBox.get(SettingsKeys.chatWallpaperPhoto) as String?;
    if (name != null) unawaited(_resolve(name));
  }

  final Future<String> Function() _folder;

  static Future<String> _defaultFolder() async =>
      p.join(await databaseDirectory(), 'wallpaper');

  static String _readId() {
    final stored = HiveBoxes.settingsBox.get(SettingsKeys.chatWallpaper);
    return stored is String && ChatWallpapers.isKnown(stored)
        ? stored
        : ChatWallpapers.doodles;
  }

  String _id;
  String? _photoPath;
  bool _disposed = false;

  /// The chosen background, an id from [ChatWallpapers].
  String get id => _id;

  /// The full path of the background photo, once known; null if none was
  /// ever picked.
  String? get photoPath => _photoPath;

  Future<void> _resolve(String name) async {
    try {
      _photoPath = p.join(await _folder(), name);
      if (!_disposed) notifyListeners();
    } on Object catch (e, st) {
      log('Chat background photo folder unavailable', error: e, stackTrace: st);
    }
  }

  Future<void> select(String id) async {
    if (id == _id || !ChatWallpapers.isKnown(id)) return;
    _id = id;
    notifyListeners();
    await HiveBoxes.settingsBox.put(SettingsKeys.chatWallpaper, id);
  }

  /// Copies [source] into the app as the background photo and selects it.
  /// The previous photo is deleted.
  Future<void> setPhoto(String source) async {
    final folder = Directory(await _folder());
    await folder.create(recursive: true);
    // A new name each time, so the image cache doesn't show the old one.
    final name =
        'chat-${DateTime.now().millisecondsSinceEpoch}'
        '${p.extension(source).toLowerCase()}';
    final target = p.join(folder.path, name);
    await File(source).copy(target);
    final old = _photoPath;
    _photoPath = target;
    _id = ChatWallpapers.photo;
    notifyListeners();
    await HiveBoxes.settingsBox.putAll({
      SettingsKeys.chatWallpaperPhoto: name,
      SettingsKeys.chatWallpaper: ChatWallpapers.photo,
    });
    if (old != null && old != target) {
      try {
        await File(old).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
