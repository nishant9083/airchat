import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

/// A still of a video and its length, both cached on disk.
class VideoThumb {
  const VideoThumb({required this.image, this.duration});

  final File image;
  final Duration? duration;
}

/// Makes video thumbnails once and keeps them, so a chat full of videos
/// shows still images instead of running a live player per bubble.
///
/// One hidden player does the work, one video at a time; it is dropped
/// after a few idle seconds. Results are keyed by the file's path, size
/// and modification time, so a replaced file gets a new thumbnail.
class VideoThumbnails {
  VideoThumbnails({Future<Directory> Function()? cacheDir})
    : _cacheDir = cacheDir ?? _defaultCacheDir;

  static Future<Directory> _defaultCacheDir() async =>
      Directory('${(await getApplicationCacheDirectory()).path}/video_thumbs');

  final Future<Directory> Function() _cacheDir;
  final Map<String, Future<VideoThumb?>> _known = {};
  Future<void> _queue = Future.value();
  Player? _player;
  VideoController? _controller;
  Timer? _idle;

  /// The thumbnail of [path], made if needed; null if it can't be.
  Future<VideoThumb?> of(String path) => _known[path] ??= _load(path);

  Future<VideoThumb?> _load(String path) async {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final stat = file.statSync();
      final key = sha1
          .convert(
            utf8.encode(
              '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}',
            ),
          )
          .toString();
      final dir = await _cacheDir();
      final image = File('${dir.path}/$key.jpg');
      final meta = File('${dir.path}/$key.json');
      if (image.existsSync()) {
        return VideoThumb(image: image, duration: _read(meta));
      }

      if (Platform.isAndroid) return await _makeAndroid(path, image, meta);

      // One at a time through the shared player. Each try is time-boxed:
      // one video that never loads must not hold up all the others.
      final done = Completer<VideoThumb?>();
      _queue = _queue.then((_) async {
        done.complete(
          await _make(
            path,
            image,
            meta,
          ).timeout(const Duration(seconds: 15), onTimeout: () => null),
        );
      });
      return await done.future;
    } catch (e) {
      log('No thumbnail for $path: $e');
      return null;
    }
  }

  static const _channel = MethodChannel('airchat/video_thumbnail');

  /// Android: the system's MediaMetadataRetriever (MainActivity.kt). A
  /// hidden media_kit player never gets its video output there (that waits
  /// for a Video widget on screen), so opening a file in it waited forever.
  Future<VideoThumb?> _makeAndroid(String path, File image, File meta) async {
    final reply = await _channel
        .invokeMapMethod<String, Object?>('make', {
          'path': path,
          'out': image.path,
          'maxSize': 480,
        })
        .timeout(const Duration(seconds: 15));
    if (!image.existsSync()) return null;
    final ms = reply?['durationMs'];
    final duration = ms is int && ms > 0 ? Duration(milliseconds: ms) : null;
    if (duration != null) {
      await meta.writeAsString(jsonEncode({'durationMs': ms}));
    }
    return VideoThumb(image: image, duration: duration);
  }

  /// Desktop and Apple: a frame from a hidden media_kit player.
  Future<VideoThumb?> _make(String path, File image, File meta) async {
    _idle?.cancel();
    try {
      final player = _player ??= Player();
      // Software decoding, so the frame is in memory for the screenshot.
      final controller = _controller ??= VideoController(
        player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: false,
        ),
      );
      await player.open(Media(path), play: false);
      await controller.waitUntilFirstFrameRendered.timeout(
        const Duration(seconds: 8),
      );
      final bytes = await player.screenshot();
      if (bytes == null || bytes.isEmpty) {
        log('Thumbnail: empty screenshot of $path');
        return null;
      }
      final duration = player.state.duration;
      await image.parent.create(recursive: true);
      await image.writeAsBytes(bytes, flush: true);
      if (duration > Duration.zero) {
        await meta.writeAsString(
          jsonEncode({'durationMs': duration.inMilliseconds}),
        );
      }
      return VideoThumb(
        image: image,
        duration: duration > Duration.zero ? duration : null,
      );
    } catch (e) {
      log('Could not make a thumbnail for $path: $e');
      return null;
    } finally {
      _idle = Timer(const Duration(seconds: 5), _release);
    }
  }

  static Duration? _read(File meta) {
    try {
      if (!meta.existsSync()) return null;
      final ms = (jsonDecode(meta.readAsStringSync()) as Map)['durationMs'];
      return ms is int ? Duration(milliseconds: ms) : null;
    } catch (_) {
      return null;
    }
  }

  void _release() {
    final player = _player;
    _player = null;
    _controller = null;
    unawaited(player?.dispose());
  }

  void dispose() {
    _idle?.cancel();
    _release();
  }
}

final videoThumbnailsProvider = Provider<VideoThumbnails>((ref) {
  final thumbs = VideoThumbnails();
  ref.onDispose(thumbs.dispose);
  return thumbs;
});

/// The thumbnail of one video file.
final videoThumbProvider = FutureProvider.family<VideoThumb?, String>(
  (ref, path) => ref.watch(videoThumbnailsProvider).of(path),
);
