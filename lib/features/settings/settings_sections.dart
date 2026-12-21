import 'dart:async';
import 'dart:io';

import 'package:airchat/app/android/keep_alive.dart';
import 'package:airchat/app/desktop/desktop_tray.dart';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/router.dart';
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
import 'package:airchat/features/home/widgets/scan_range_dialog.dart';
import 'package:airchat/features/qr/qr_flow.dart';
import 'package:airchat/features/settings/settings_screen.dart';
import 'package:airchat/features/settings/widgets/battery_optimization_tile.dart';
import 'package:airchat/features/settings/widgets/chat_wallpaper_picker.dart';
import 'package:airchat/features/settings/widgets/theme_mode_picker.dart';
import 'package:airchat/features/whats_new/whats_new.dart';
import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart'
    show ServerStatus;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

/// The options of one [SettingsSection], as a scrolling list.
class SettingsSectionBody extends StatelessWidget {
  const SettingsSectionBody(this.section, {super.key});

  final SettingsSection section;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: switch (section) {
        SettingsSection.profile => const _ProfileSettings(),
        SettingsSection.appearance => const _AppearanceSettings(),
        SettingsSection.notifications => const _NotificationSettings(),
        SettingsSection.media => const _MediaSettings(),
        SettingsSection.connection => const _ConnectionSettings(),
        SettingsSection.help => const _HelpSettings(),
      },
    ),
  );
}

class _Options extends StatelessWidget {
  const _Options(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: Spacing.xxl),
    children: children,
  );
}

/// A small heading over a few related options.
class _Heading extends StatelessWidget {
  const _Heading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.l,
        Spacing.l,
        Spacing.l,
        Spacing.xs,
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

/// A switch for a boolean setting in the settings box. [then] runs after
/// the new value is saved.
class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch({
    required this.settingKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.then,
  });

  final String settingKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final Future<void> Function(bool value)? then;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: HiveBoxes.settingsBox.listenable(keys: [settingKey]),
    builder: (context, box, _) => SwitchListTile(
      secondary: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      value: box.get(settingKey, defaultValue: true) as bool,
      onChanged: (v) async {
        await box.put(settingKey, v);
        await then?.call(v);
      },
    ),
  );
}

// --- Profile ---------------------------------------------------------------

class _ProfileSettings extends ConsumerStatefulWidget {
  const _ProfileSettings();

  @override
  ConsumerState<_ProfileSettings> createState() => _ProfileSettingsState();
}

class _ProfileSettingsState extends ConsumerState<_ProfileSettings> {
  final _name = TextEditingController();
  final _box = HiveBoxes.settingsBox;

  String get _savedName =>
      _box.get(SettingsKeys.displayName, defaultValue: 'AirChatUser') as String;

  @override
  void initState() {
    super.initState();
    _name.text = _savedName;
    _name.addListener(() => setState(() {}));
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
  Widget build(BuildContext context) => _Options([
    const SizedBox(height: Spacing.xl),
    Center(child: PeerAvatar(name: _savedName, radius: 48)),
    const SizedBox(height: Spacing.xl),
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
    ListTile(
      leading: const Icon(Icons.qr_code_2),
      title: const Text('My QR code'),
      subtitle: const Text('Another device scans it to connect and verify you'),
      onTap: () => unawaited(showMyCodeSheet(context, ref)),
    ),
  ]);
}

// --- Appearance ------------------------------------------------------------

class _AppearanceSettings extends StatelessWidget {
  const _AppearanceSettings();

  @override
  Widget build(BuildContext context) => const _Options([
    _Heading('Theme'),
    Padding(
      padding: EdgeInsets.symmetric(horizontal: Spacing.l),
      child: ThemeModePicker(),
    ),
    SystemColorsSwitch(),
    _Heading('Chat background'),
    ChatWallpaperPicker(),
  ]);
}

// --- Notifications and calls ----------------------------------------------

class _NotificationSettings extends StatelessWidget {
  const _NotificationSettings();

  @override
  Widget build(BuildContext context) => _Options([
    const _Heading('Messages'),
    _SettingSwitch(
      settingKey: SettingsKeys.messageNotifications,
      icon: Icons.notifications_outlined,
      title: 'Message notifications',
      subtitle: 'While AirChat is in the background',
      then: (v) async {
        if (v) await NotificationUtil.requestPermission();
      },
    ),
    if (CallKitSystemCallUi.supported) ...[
      const _Heading('Calls'),
      _SettingSwitch(
        settingKey: SettingsKeys.systemCallScreen,
        icon: Icons.ring_volume_outlined,
        title: "Use the phone's call screen",
        subtitle:
            'Incoming calls ring like phone calls, even on the lock '
            'screen, while AirChat is in the background',
        then: (v) async {
          if (v) await CallKitSystemCallUi.requestPermissions();
        },
      ),
    ],
  ]);
}

// --- Storage and media -----------------------------------------------------

class _MediaSettings extends ConsumerWidget {
  const _MediaSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Options([
    if (MediaLibrary.hasGallery) ...[
      const _Heading('Gallery'),
      _SettingSwitch(
        settingKey: SettingsKeys.showMediaInGallery,
        icon: Icons.photo_library_outlined,
        title: Platform.isIOS
            ? 'Save media to Photos'
            : 'Show media in the gallery',
        subtitle: Platform.isIOS
            ? 'Photos and videos you receive are saved to the AirChat album'
            : 'Photos and videos you receive appear in Gallery as AirChat '
                  'Images and AirChat Video',
        then: (v) =>
            ref.read(mediaLibraryProvider).prepare(visible: v, rescan: true),
      ),
    ],
    const _Heading('Storage'),
    const _MediaFolderTile(),
  ]);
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
        trailing: media != null && isDesktop
            ? const Icon(Icons.open_in_new)
            : null,
        onTap: media == null || !isDesktop
            ? null
            : () => unawaited(OpenFile.open(media)),
      );
    },
  );
}

// --- Connection ------------------------------------------------------------

class _ConnectionSettings extends ConsumerStatefulWidget {
  const _ConnectionSettings();

  @override
  ConsumerState<_ConnectionSettings> createState() =>
      _ConnectionSettingsState();
}

class _ConnectionSettingsState extends ConsumerState<_ConnectionSettings> {
  late final Future<List<String>> _addresses = ref
      .read(connectionServiceProvider)
      .localAddresses();
  bool _checking = false;

  Future<void> _checkServer() async {
    setState(() => _checking = true);
    final status = await ref.read(connectionServiceProvider).checkServerNow();
    if (!mounted) return;
    setState(() => _checking = false);
    SnackbarUtil.show(
      context,
      message: status == ServerStatus.listening
          ? 'Other devices can connect to this one'
          : "Other devices can't connect to this one. See the connection log.",
    );
  }

  static String _serverText(ServerStatus status, int port) => switch (status) {
    ServerStatus.listening =>
      'Other devices can connect to this one (port $port)',
    ServerStatus.stopped => 'Starting…',
    ServerStatus.notListening =>
      "Port $port couldn't be opened: another app may be using it, or it "
          'is blocked',
    ServerStatus.notResponding =>
      'Not answering, even after restarting the server. Restart AirChat.',
  };

  @override
  Widget build(BuildContext context) {
    final connection = ref.read(connectionServiceProvider);
    return _Options([
      const _Heading('This device'),
      FutureBuilder(
        future: _addresses,
        builder: (context, snap) {
          final list = snap.data ?? const <String>[];
          return ListTile(
            leading: const Icon(Icons.lan_outlined),
            title: const Text('Addresses'),
            subtitle: Text(switch (snap.connectionState) {
              ConnectionState.done when list.isEmpty => 'No network connection',
              ConnectionState.done =>
                list.map((a) => '$a:${connection.tcpPort}').join('\n'),
              _ => 'Looking up addresses…',
            }),
          );
        },
      ),
      ValueListenableBuilder(
        valueListenable: connection.serverStatus,
        builder: (context, status, _) {
          final ok =
              status == ServerStatus.listening ||
              status == ServerStatus.stopped;
          return ListTile(
            leading: Icon(
              ok ? Icons.call_received : Icons.error_outline,
              color: ok ? null : Theme.of(context).colorScheme.error,
            ),
            title: const Text('Receiving connections'),
            subtitle: Text(_serverText(status, connection.tcpPort)),
            trailing: _checking
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: () => unawaited(_checkServer()),
                    child: const Text('Check'),
                  ),
          );
        },
      ),
      ListTile(
        leading: const Icon(Icons.receipt_long_outlined),
        title: const Text('Connection log'),
        subtitle: const Text(
          'Connections, failed attempts and network changes',
        ),
        onTap: () => unawaited(context.openConnectionLog()),
      ),
      ListTile(
        leading: const Icon(Icons.add_link),
        title: const Text('Connect by address'),
        subtitle: const Text('For networks that block discovery'),
        onTap: () => unawaited(showConnectByAddressDialog(context)),
      ),
      ListTile(
        leading: const Icon(Icons.radar),
        title: const Text('Scan network range'),
        subtitle: const Text('Find devices on other parts of a large network'),
        onTap: () => unawaited(showScanRangeDialog(context)),
      ),
      const _SettingSwitch(
        settingKey: SettingsKeys.searchKnownRanges,
        icon: Icons.travel_explore,
        title: 'Look for contacts where they were last seen',
        subtitle:
            'When a contact can\'t be reached, ask the addresses around '
            'where it was last seen, now and then',
      ),
      if (AndroidKeepAlive.supported || DesktopTray.supported)
        const _Heading('In the background'),
      if (AndroidKeepAlive.supported) ...[
        const _SettingSwitch(
          settingKey: SettingsKeys.stayReachable,
          icon: Icons.wifi_tethering,
          title: 'Stay reachable in the background',
          subtitle:
              'Keeps AirChat running with an ongoing notification, so '
              'messages and calls arrive. Uses some battery.',
        ),
        const BatteryOptimizationTile(),
      ],
      if (DesktopTray.supported)
        const _SettingSwitch(
          settingKey: SettingsKeys.closeToTray,
          icon: Icons.minimize_outlined,
          title: 'Keep running in the tray',
          subtitle:
              'Closing the window keeps AirChat reachable. Quit from the '
              'tray icon.',
        ),
    ]);
  }
}

// --- Help ------------------------------------------------------------------

class _HelpSettings extends StatelessWidget {
  const _HelpSettings();

  @override
  Widget build(BuildContext context) => _Options([
    ListTile(
      leading: const Icon(Icons.wifi_find_outlined),
      title: const Text("Can't see a device?"),
      subtitle: const Text('Checks and tips for finding other devices'),
      onTap: () => unawaited(context.openTroubleshooter()),
    ),
    if (isDesktop)
      ListTile(
        leading: const Icon(Icons.keyboard_outlined),
        title: const Text('Keyboard shortcuts'),
        subtitle: Text('$primaryModifierLabel+/ shows them anywhere'),
        onTap: () => unawaited(showShortcutsDialog(context)),
      ),
    const WhatsNewTile(),
    const AboutListTile(
      icon: Icon(Icons.info_outline),
      applicationIcon: AirChatLogo(size: 56),
      applicationName: 'AirChat',
      applicationLegalese:
          'Private chat, files and calls over your local network.',
      child: Text('About AirChat and licences'),
    ),
  ]);
}
