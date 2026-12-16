import 'dart:async';
import 'dart:io';

import 'package:airchat/app/android/keep_alive.dart';
import 'package:airchat/app/desktop/desktop_tray.dart';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/core/storage/media_library.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/features/calls/system_call_ui.dart';
import 'package:airchat/features/chat/send_files.dart' show isDesktop;
import 'package:airchat/features/home/widgets/connect_by_address_dialog.dart';
import 'package:airchat/features/qr/qr_flow.dart';
import 'package:airchat/features/settings/widgets/battery_optimization_tile.dart';
import 'package:airchat/features/settings/widgets/theme_mode_picker.dart';
import 'package:airchat/features/whats_new/whats_new.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

/// Settings, on every platform: profile, appearance, notifications,
/// network and about. See `docs/features/settings.md`.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _name = TextEditingController();
  final _box = HiveBoxes.settingsBox;
  late Future<List<String>> _addresses;

  String get _savedName =>
      _box.get(SettingsKeys.displayName, defaultValue: 'AirChatUser') as String;

  @override
  void initState() {
    super.initState();
    _name.text = _savedName;
    _name.addListener(() => setState(() {}));
    _addresses = ref.read(connectionServiceProvider).localAddresses();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _nameChanged {
    final n = _name.text.trim();
    return n.isNotEmpty && n != _savedName;
  }

  /// Saves the name and, if discovery is running, restarts it so other
  /// devices see the new name.
  Future<void> _saveName() async {
    if (!_nameChanged) return;
    await _box.put(SettingsKeys.displayName, _name.text.trim());
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {});
    SnackbarUtil.show(context, message: 'Name saved');
    if (ref.read(connectionStateProvider).discovering) {
      final connection = ref.read(connectionServiceProvider);
      try {
        await connection.stopDiscovery();
        await connection.startDiscovery();
      } catch (e) {
        log('Restarting discovery after rename failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = ref.read(connectionServiceProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.only(bottom: Spacing.xxl),
            children: [
              const _Section('Profile'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                child: TextField(
                  controller: _name,
                  maxLength: 32,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveName(),
                  decoration: InputDecoration(
                    labelText: 'Your name',
                    helperText: 'Shown to devices on the network',
                    prefixIcon: const Icon(Icons.person_outline),
                    suffixIcon: _nameChanged
                        ? IconButton(
                            tooltip: 'Save name',
                            icon: const Icon(Icons.check),
                            onPressed: _saveName,
                          )
                        : null,
                  ),
                ),
              ),
              const _Section('Appearance'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: Spacing.l),
                child: ThemeModePicker(),
              ),
              const SystemColorsSwitch(),
              const _Section('Media'),
              if (MediaLibrary.hasGallery)
                ValueListenableBuilder(
                  valueListenable: _box.listenable(
                    keys: [SettingsKeys.showMediaInGallery],
                  ),
                  builder: (context, box, _) => SwitchListTile(
                    secondary: const Icon(Icons.photo_library_outlined),
                    title: Text(
                      Platform.isIOS
                          ? 'Save media to Photos'
                          : 'Show media in the gallery',
                    ),
                    subtitle: Text(
                      Platform.isIOS
                          ? 'Photos and videos you receive are saved to the '
                                'AirChat album'
                          : 'Photos and videos you receive appear in '
                                'Gallery as AirChat Images and AirChat Video',
                    ),
                    value:
                        box.get(
                              SettingsKeys.showMediaInGallery,
                              defaultValue: true,
                            )
                            as bool,
                    onChanged: (v) async {
                      await box.put(SettingsKeys.showMediaInGallery, v);
                      await ref
                          .read(mediaLibraryProvider)
                          .prepare(visible: v, rescan: true);
                    },
                  ),
                ),
              const _MediaFolderTile(),
              const _Section('Notifications'),
              ValueListenableBuilder(
                valueListenable: _box.listenable(
                  keys: [SettingsKeys.messageNotifications],
                ),
                builder: (context, box, _) => SwitchListTile(
                  secondary: const Icon(Icons.notifications_outlined),
                  title: const Text('Message notifications'),
                  subtitle: const Text('While AirChat is in the background'),
                  value:
                      box.get(
                            SettingsKeys.messageNotifications,
                            defaultValue: true,
                          )
                          as bool,
                  onChanged: (v) async {
                    await box.put(SettingsKeys.messageNotifications, v);
                    if (v) await NotificationUtil.requestPermission();
                  },
                ),
              ),
              if (CallKitSystemCallUi.supported)
                ValueListenableBuilder(
                  valueListenable: _box.listenable(
                    keys: [SettingsKeys.systemCallScreen],
                  ),
                  builder: (context, box, _) => SwitchListTile(
                    secondary: const Icon(Icons.ring_volume_outlined),
                    title: const Text("Use the phone's call screen"),
                    subtitle: const Text(
                      'Incoming calls ring like phone calls, even on the '
                      'lock screen, while AirChat is in the background',
                    ),
                    value:
                        box.get(
                              SettingsKeys.systemCallScreen,
                              defaultValue: true,
                            )
                            as bool,
                    onChanged: (v) async {
                      await box.put(SettingsKeys.systemCallScreen, v);
                      if (v) await CallKitSystemCallUi.requestPermissions();
                    },
                  ),
                ),
              if (AndroidKeepAlive.supported) ...[
                ValueListenableBuilder(
                  valueListenable: _box.listenable(
                    keys: [SettingsKeys.stayReachable],
                  ),
                  builder: (context, box, _) => SwitchListTile(
                    secondary: const Icon(Icons.wifi_tethering),
                    title: const Text('Stay reachable in the background'),
                    subtitle: const Text(
                      'Keeps AirChat running with an ongoing notification, '
                      'so messages and calls arrive. Uses some battery.',
                    ),
                    value:
                        box.get(SettingsKeys.stayReachable, defaultValue: true)
                            as bool,
                    onChanged: (v) => box.put(SettingsKeys.stayReachable, v),
                  ),
                ),
                const BatteryOptimizationTile(),
              ],
              if (DesktopTray.supported)
                ValueListenableBuilder(
                  valueListenable: _box.listenable(
                    keys: [SettingsKeys.closeToTray],
                  ),
                  builder: (context, box, _) => SwitchListTile(
                    secondary: const Icon(Icons.minimize_outlined),
                    title: const Text('Keep running in the tray'),
                    subtitle: const Text(
                      'Closing the window keeps AirChat reachable. '
                      'Quit from the tray icon.',
                    ),
                    value:
                        box.get(SettingsKeys.closeToTray, defaultValue: true)
                            as bool,
                    onChanged: (v) => box.put(SettingsKeys.closeToTray, v),
                  ),
                ),
              if (DesktopTray.supported)
                ListTile(
                  leading: const Icon(Icons.keyboard_outlined),
                  title: const Text('Keyboard shortcuts'),
                  subtitle: Text('$primaryModifierLabel+/ shows them anywhere'),
                  onTap: () => showShortcutsDialog(context),
                ),
              const _Section('Network'),
              FutureBuilder(
                future: _addresses,
                builder: (context, snap) {
                  final list = snap.data ?? const <String>[];
                  return ListTile(
                    leading: const Icon(Icons.lan_outlined),
                    title: const Text('This device'),
                    subtitle: Text(switch (snap.connectionState) {
                      ConnectionState.done when list.isEmpty =>
                        'No network connection',
                      ConnectionState.done =>
                        list.map((a) => '$a:${connection.tcpPort}').join('\n'),
                      _ => 'Looking up addresses…',
                    }),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.qr_code_2),
                title: const Text('My QR code'),
                subtitle: const Text(
                  'Another device scans it to connect and verify you',
                ),
                onTap: () => unawaited(showMyCodeSheet(context, ref)),
              ),
              ListTile(
                leading: const Icon(Icons.add_link),
                title: const Text('Connect by address'),
                subtitle: const Text('For networks that block discovery'),
                onTap: () => unawaited(showConnectByAddressDialog(context)),
              ),
              const _Section('About'),
              const WhatsNewTile(),
              const AboutListTile(
                icon: Icon(Icons.info_outline),
                applicationName: 'AirChat',
                applicationLegalese:
                    'Private chat, files and calls over your local network.',
                child: Text('About AirChat and licences'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.l,
        Spacing.xl,
        Spacing.l,
        Spacing.s,
      ),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

/// Where received and sent files are kept. On desktop, tapping opens the
/// folder.
class _MediaFolderTile extends StatelessWidget {
  const _MediaFolderTile();

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: getAirChatFilesDir(),
    builder: (context, snapshot) {
      final dir = snapshot.data;
      final media = dir == null ? null : '$dir${Platform.pathSeparator}Media';
      return ListTile(
        leading: const Icon(Icons.folder_outlined),
        title: const Text('Media folder'),
        subtitle: Text(
          media ??
              (Platform.isIOS ? 'Files app → On My iPhone → AirChat' : '…'),
        ),
        onTap: media == null || !isDesktop
            ? null
            : () => unawaited(OpenFile.open(media)),
      );
    },
  );
}
