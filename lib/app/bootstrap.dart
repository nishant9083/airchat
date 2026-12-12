import 'dart:developer';
import 'dart:io';

import 'package:airchat/app/navigation.dart';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/connection_service_transport.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/legacy/hive_importer.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/calls/call_overlay_service.dart';
import 'package:airchat/hive_registrar.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Initialises every platform service the app needs before the first frame
/// and returns the provider container the app runs in.
///
/// Order matters: storage must be ready before any widget reads it, and the
/// chat service must be listening before the first message can arrive.
/// See `docs/architecture/overview.md`.
Future<ProviderContainer> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();

  await _initSettings();
  final db = AppDatabase.open();
  await _importLegacyHistory(db);
  await MessageRepository(db).failInterruptedTransfers();

  await NotificationUtil.initialize();
  DraggableOverlayService.initialize(navigatorKey);

  // The hooks read UI state through the container, created just below.
  late final ProviderContainer container;
  final chat = ChatService(
    peers: PeerRepository(db),
    messages: MessageRepository(db),
    transport: const ConnectionServiceTransport(),
    sentFilesDir: () async => p.join(await getReceivedFilesDir(), 'sent'),
    hooks: ChatHooks(
      isInForeground: () =>
          container.read(connectionStateProvider).appState ==
          AppLifecycleState.resumed,
      isChatOpen: (peerId) =>
          container.read(connectionStateProvider).inChatUserId == peerId,
      notifyMessage: (title, body) => NotificationUtil.showNotification(
        id: _notificationId(),
        title: title,
        body: body,
      ),
      notifyIncomingCall: (name) => NotificationUtil.showIncomingCall(
        id: _notificationId(),
        callerName: name,
      ),
    ),
  );
  container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      chatServiceProvider.overrideWithValue(chat),
    ],
  );
  chat.start();
  return container;
}

int _notificationId() => DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;

/// Settings stay in Hive for now (read synchronously at startup).
Future<void> _initSettings() async {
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
  await Hive.openBox<dynamic>(HiveBoxes.settings);

  final settings = HiveBoxes.settingsBox;
  if (settings.get(SettingsKeys.userId) == null) {
    await settings.put(SettingsKeys.userId, const Uuid().v4());
  }
}

/// Copies v1 chat history from Hive into the database, once. The Hive files
/// are kept as a backup. If the import fails it is retried on next start.
Future<void> _importLegacyHistory(AppDatabase db) async {
  final settings = HiveBoxes.settingsBox;
  if (settings.get(SettingsKeys.historyImported) == true) return;
  try {
    final box = await HiveBoxes.openChatUsers();
    final count = await HiveImporter(db).import(box.values);
    await box.close();
    await settings.put(SettingsKeys.historyImported, true);
    log('Imported $count messages from v1 storage');
  } catch (e, st) {
    log('Importing v1 chat history failed', error: e, stackTrace: st);
  }
}
