import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/features/share/shared_content.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Content other apps share to AirChat, waiting to be sent.
///
/// - **Android:** `ShareReceiverActivity` copies the shared files into the
///   app's cache (`cache/shared/<id>`) and queues them; this collects them
///   over the `airchat/share` channel at start and whenever the native side
///   says more arrived.
/// - **Windows** (MSIX installs): the runner reads the share activation and
///   starts AirChat with `--share=<json file>`; a second copy started this
///   way hands the file to the running one (`SingleInstance`), which calls
///   [addFromFile].
///
/// `ShareListener` shows each share in turn ([next]) on the share page.
class ShareInbox {
  ShareInbox({MethodChannel? channel, bool? android, String? tempDir})
    : _channel = channel ?? const MethodChannel('airchat/share'),
      _android = android ?? Platform.isAndroid,
      _tempDir = tempDir ?? Directory.systemTemp.path;

  final MethodChannel _channel;
  final bool _android;
  final String _tempDir;
  String? _androidShareDir;

  final _pending = <SharedContent>[];
  final _arrived = StreamController<void>.broadcast();
  final _failed = StreamController<String>.broadcast();

  /// Fires when a share is added; take it with [next].
  Stream<void> get arrived => _arrived.stream;

  /// A share that couldn't be read, with why in a few words ("permission
  /// denied"): the sending app didn't let AirChat open its files.
  Stream<String> get failed => _failed.stream;

  bool get hasPending => _pending.isNotEmpty;

  /// The oldest share not shown yet, removed from the inbox.
  SharedContent? next() => _pending.isEmpty ? null : _pending.removeAt(0);

  /// Starts collecting shares from the platform.
  Future<void> start() async {
    if (!_android) return;
    _androidShareDir = p.join(
      (await getApplicationCacheDirectory()).path,
      'shared',
    );
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await _collect();
    });
    await _collect();
  }

  Future<void> _collect() async {
    try {
      final list = await _channel.invokeListMethod<Object?>('takePending');
      for (final raw in list ?? const <Object?>[]) {
        final error = raw is Map ? raw['error'] : null;
        if (error is String) {
          _failed.add(error.length > 60 ? error.substring(0, 60) : error);
          continue;
        }
        add(SharedContent.fromMap(raw, isOwnedShareDir: _isOwnedShareDir));
      }
    } on MissingPluginException {
      // Not on a device (tests).
    } catch (e) {
      log('Reading shared content failed: $e');
    }
  }

  /// Queues [content] (ignored if null or empty).
  void add(SharedContent? content) {
    if (content == null || content.isEmpty) return;
    _pending.add(content);
    _arrived.add(null);
  }

  /// Reads a share the Windows runner wrote ([jsonPath], from `--share=`),
  /// then deletes that file. Only files AirChat's runner writes are read:
  /// `AirChat-share-*.json` in the temp folder.
  Future<void> addFromFile(String jsonPath) async {
    if (!isShareFile(jsonPath)) {
      log('Ignoring a share file outside the temp folder: $jsonPath');
      return;
    }
    final file = File(jsonPath);
    try {
      final raw = jsonDecode(await file.readAsString());
      add(SharedContent.fromMap(raw, isOwnedShareDir: _isOwnedShareDir));
    } catch (e) {
      log('Reading the shared content failed: $e');
    } finally {
      if (await file.exists()) {
        await file.delete().catchError((Object _) => file);
      }
    }
  }

  /// `--share=<path>` from the launch arguments, if any.
  static String? shareArgument(List<String> args) {
    for (final a in args) {
      if (a.startsWith('--share=')) return a.substring('--share='.length);
    }
    return null;
  }

  /// A JSON file the Windows runner wrote for a share.
  bool isShareFile(String path) {
    final f = p.normalize(p.absolute(path));
    return p.equals(p.dirname(f), _tempDir) &&
        RegExp(r'^AirChat-share-\d+\.json$').hasMatch(p.basename(f));
  }

  /// A folder AirChat made to hold copies of shared files (and so may
  /// delete): `AirChat-share-<n>` in the temp folder (Windows), or a
  /// folder in the app cache's `shared` folder (Android).
  bool _isOwnedShareDir(String dir) {
    // Normalised first, so `shared/..` can't stand for the cache itself.
    final d = p.normalize(p.absolute(dir));
    final name = p.basename(d);
    final android = _androidShareDir;
    if (android != null &&
        p.equals(p.dirname(d), android) &&
        RegExp(r'^[0-9a-f-]{8,}$').hasMatch(name)) {
      return true;
    }
    return p.equals(p.dirname(d), _tempDir) &&
        RegExp(r'^AirChat-share-\d+$').hasMatch(name);
  }

  /// For tests: asks the platform for pending shares.
  @visibleForTesting
  Future<void> collectForTest() => _collect();

  /// For tests: treat [dir] as the Android shares folder.
  @visibleForTesting
  set androidShareDirForTest(String dir) => _androidShareDir = dir;

  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _arrived.close();
    await _failed.close();
  }
}

final shareInboxProvider = Provider<ShareInbox>((ref) {
  final inbox = ShareInbox();
  ref.onDispose(inbox.dispose);
  return inbox;
});
