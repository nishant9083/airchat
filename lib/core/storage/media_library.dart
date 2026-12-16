import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;

/// Makes received photos and videos show in the phone's gallery, like other
/// messengers do, and keeps everything else out of it.
///
/// - Android: the `Media/` folders live on shared storage. Hidden folders get
///   a `.nomedia` file; new photos and videos are handed to the media
///   scanner so they appear at once (otherwise only at the next full scan).
/// - iPhone: there's no shared folder, so photos and videos are saved to the
///   Photos app (asking once for permission to add).
/// - Desktop: nothing to do; the folders are just folders.
class MediaLibrary {
  MediaLibrary({
    required this.root,
    MethodChannel? channel,
    @visibleForTesting bool? android,
  }) : _channel = channel ?? const MethodChannel('airchat/media'),
       _android = android ?? Platform.isAndroid;

  /// The app's files folder (`getAirChatFilesDir`).
  final Future<String> Function() root;
  final MethodChannel _channel;
  final bool _android;

  /// Whether this platform has a gallery to show media in.
  static bool get hasGallery => Platform.isAndroid || Platform.isIOS;

  /// The user's choice ([SettingsKeys.showMediaInGallery]), default on.
  static bool get visibleSetting =>
      HiveBoxes.settingsBox.get(
            SettingsKeys.showMediaInGallery,
            defaultValue: true,
          )
          as bool;

  /// Creates every media folder and sets which are hidden. With [visible]
  /// false, received photos and videos are hidden too, from then on: what
  /// the gallery already shows stays (gallery apps keep their own list).
  /// With [visible] and [rescan] (the user turned it back on), the existing
  /// photos and videos are scanned so they all show again.
  Future<void> prepare({required bool visible, bool rescan = false}) async {
    final base = await root();
    for (final folder in MediaFolder.values) {
      for (final sent in [false, true]) {
        final dir = Directory(p.join(base, folder.path(sent: sent)));
        await dir.create(recursive: true);
        if (!_android) continue;
        final hidden =
            sent || folder.alwaysHidden || (folder.galleryMedia && !visible);
        await _setNoMedia(dir, hidden);
      }
    }
    if (rescan && visible && _android) {
      final paths = <String>[];
      for (final folder in MediaFolder.values.where((f) => f.galleryMedia)) {
        final dir = Directory(p.join(base, folder.path()));
        await for (final e in dir.list()) {
          if (e is File && !p.basename(e.path).startsWith('.')) {
            paths.add(e.path);
          }
        }
      }
      await _scan(paths);
    }
  }

  /// A file finished arriving: show it in the gallery if it's a photo or
  /// video and [visible] is on.
  Future<void> received(
    String path, {
    required String kind,
    required bool visible,
  }) async {
    if (!visible || !(_android || Platform.isIOS)) return;
    final folder = MediaFolder.of(kind, fileName: path);
    if (!folder.galleryMedia) return;
    try {
      if (_android) {
        await _scan([path]);
      } else if (Platform.isIOS) {
        // Saving into the AirChat album needs album access, asked once.
        if (!await Gal.hasPermission(toAlbum: true) &&
            !await Gal.requestPermission(toAlbum: true)) {
          return;
        }
        if (folder == MediaFolder.video) {
          await Gal.putVideo(path, album: 'AirChat');
        } else {
          await Gal.putImage(path, album: 'AirChat');
        }
      }
    } catch (e) {
      // The chat has the file either way.
      log('Could not add $path to the gallery: $e');
    }
  }

  Future<void> _scan(List<String> paths) async {
    if (paths.isEmpty) return;
    await _invoke('scan', {'paths': paths});
  }

  Future<void> _invoke(String method, Map<String, Object> args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Tests and platforms without the channel.
    }
  }

  static Future<void> _setNoMedia(Directory dir, bool hidden) async {
    final marker = File(p.join(dir.path, '.nomedia'));
    final exists = await marker.exists();
    if (hidden && !exists) await marker.create();
    if (!hidden && exists) await marker.delete();
  }
}

final mediaLibraryProvider = Provider<MediaLibrary>(
  (ref) => MediaLibrary(root: getAirChatFilesDir),
);
