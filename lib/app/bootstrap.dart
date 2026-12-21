import 'dart:async';
import 'dart:io';

import 'package:airchat/app/desktop/desktop_tray.dart';
import 'package:airchat/app/desktop/single_instance.dart';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/providers/theme_provider.dart';
import 'package:airchat/app/theme/system_colors.dart';
import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/crypto/identity_store.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/core/storage/media_library.dart';
import 'package:airchat/core/storage/secret_store.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/connection_service_transport.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/db_peer_address_book.dart';
import 'package:airchat/data/db_peer_trust.dart';
import 'package:airchat/data/legacy/hive_importer.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/identity_repository.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_address_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:airchat/features/share/share_inbox.dart';
import 'package:airchat/features/whats_new/whats_new.dart';
import 'package:airchat/hive_registrar.g.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
///
/// [args] are the launch arguments: on Windows, `--share=<file>` when
/// started by "Share → AirChat" (see `ShareInbox`).
Future<ProviderContainer> bootstrap([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  final shared = ShareInbox.shareArgument(args);
  // Shares handed over by later instances before the app is up.
  final early = <String>[];
  ProviderContainer? ready;
  // Before any storage opens: a second copy must not touch the same files.
  if (DesktopTray.supported) {
    final instance = await SingleInstance.claim(
      payload: shared == null ? null : 'share=$shared',
      onActivate: (payload) {
        unawaited(DesktopTray.instance?.show());
        if (payload != null && payload.startsWith('share=')) {
          final path = payload.substring('share='.length);
          final app = ready;
          if (app == null) {
            early.add(path);
          } else {
            unawaited(app.read(shareInboxProvider).addFromFile(path));
          }
        }
      },
    );
    if (instance == null) exit(0);
  }
  MediaKit.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();

  await _initSettings();
  final identity = await _loadIdentity();
  final db = AppDatabase.open();
  await _importLegacyHistory(db);
  await MessageRepository(db).recoverAfterRestart();
  final connection = ConnectionService(LanConnectionService())
    ..configureSecurity(
      identity: identity,
      trust: DbPeerTrust(
        identities: IdentityRepository(db),
        peers: PeerRepository(db),
        messages: MessageRepository(db),
      ),
    )
    ..configureAddressBook(
      DbPeerAddressBook(
        peers: PeerRepository(db),
        addresses: PeerAddressRepository(db),
      ),
    );

  await NotificationUtil.initialize();
  _registerLicenses();
  final accent = await loadSystemAccent();

  // Media folders and which of them the gallery sees.
  final media = MediaLibrary(root: getAirChatFilesDir);
  unawaited(
    media
        .prepare(visible: MediaLibrary.visibleSetting)
        .catchError((Object e) => log('Preparing media folders failed: $e')),
  );
  // Edited photos left from a send that was cut short (sent ones were
  // copied into the Sent folder).
  unawaited(
    clearEditedPhotos().catchError(
      (Object e) => log('Clearing edited photos failed: $e'),
    ),
  );

  // The hooks read UI state through the container, created just below.
  late final ProviderContainer container;
  final chat = ChatService(
    peers: PeerRepository(db),
    messages: MessageRepository(db),
    transport: ConnectionServiceTransport(connection),
    filesDir: getAirChatFilesDir,
    hooks: ChatHooks(
      isInForeground: () =>
          !(DesktopTray.instance?.isHidden ?? false) &&
          container.read(connectionStateProvider).appState ==
              AppLifecycleState.resumed,
      isChatOpen: (peerId) =>
          container.read(connectionStateProvider).inChatUserId == peerId,
      mediaReceived: (path, kind) => media.received(
        path,
        kind: kind.name,
        visible: MediaLibrary.visibleSetting,
      ),
      notifyMessage: (peerId, title, body) async {
        final enabled =
            HiveBoxes.settingsBox.get(
                  SettingsKeys.messageNotifications,
                  defaultValue: true,
                )
                as bool;
        if (!enabled) return;
        await NotificationUtil.showNotification(
          id: _notificationId(),
          title: title,
          body: body,
          target: NotificationTarget.chat(peerId),
        );
      },
      notifyIncomingCall: (peerId, name) => NotificationUtil.showIncomingCall(
        id: _notificationId(),
        callerName: name,
        peerId: peerId,
      ),
    ),
  );
  container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectionServiceProvider.overrideWithValue(connection),
      chatServiceProvider.overrideWithValue(chat),
      deviceIdentityProvider.overrideWithValue(identity),
      systemAccentProvider.overrideWithValue(accent),
      mediaLibraryProvider.overrideWithValue(media),
    ],
  );
  chat.start();
  final inbox = container.read(shareInboxProvider);
  for (final path in [?shared, ...early]) {
    await inbox.addFromFile(path);
  }
  ready = container;
  await DesktopTray.init();
  DesktopTray.instance?.onQuit = () async {
    await chat.stop();
    await connection.dispose();
  };
  return container;
}

/// Adds licences of bundled assets to the licences page.
void _registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Poppins (font)',
    ], await rootBundle.loadString('assets/fonts/poppins/OFL.txt'));
  });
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
    // A fresh install has nothing to catch up on: no "what's new".
    try {
      await settings.put(
        SettingsKeys.lastSeenVersion,
        await WhatsNew.currentVersion(),
      );
    } catch (_) {}
  }
}

/// Loads this install's identity key, creating it on first start. It lives
/// in the platform keystore; see [IdentityStore] for the move from the
/// settings file and the fallback.
Future<DeviceIdentity> _loadIdentity() => IdentityStore(
  secure: const PlatformSecretStore(),
  fallback: BoxSecretStore(HiveBoxes.settingsBox),
).load();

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
