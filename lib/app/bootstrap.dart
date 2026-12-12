import 'dart:io';

import 'package:airchat/app/navigation.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/transfer_tracker.dart';
import 'package:airchat/features/calls/call_overlay_service.dart';
import 'package:airchat/hive_registrar.g.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Initialises every platform service the app needs before the first frame.
///
/// Order matters: media and storage must be ready before any widget reads
/// them, and notifications must be initialised before the first message can
/// arrive. See `docs/architecture/overview.md`.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();

  await _initStorage();
  await NotificationUtil.initialize();
  DraggableOverlayService.initialize(navigatorKey);
  TransferTracker.instance.start();
}

Future<void> _initStorage() async {
  await Hive.initFlutter();
  if (Platform.isWindows) {
    // Windows keeps data in %LOCALAPPDATA%\AirChat (where v1.0 stored it), so
    // existing chat history is preserved across upgrades.
    final base =
        Platform.environment['LOCALAPPDATA'] ??
        (await getApplicationDocumentsDirectory()).path;
    Hive.init(p.join(base, 'AirChat'));
  }
  Hive.registerAdapters();
  await HiveBoxes.openAll();

  final settings = HiveBoxes.settingsBox;
  if (settings.get(SettingsKeys.userId) == null) {
    await settings.put(SettingsKeys.userId, const Uuid().v4());
  }
}
