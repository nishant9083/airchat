import 'dart:async';

import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/qr/qr_flow.dart';
import 'package:airchat/features/settings/settings_sections.dart';
import 'package:airchat/shared/layout/window_size.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';

/// The groups of settings, each a page of its own.
enum SettingsSection {
  profile('Profile', 'Your name and QR code', Icons.person_outline),
  appearance('Appearance', 'Theme and colours', Icons.palette_outlined),
  notifications(
    'Notifications and calls',
    'Message alerts, call screen',
    Icons.notifications_outlined,
  ),
  media(
    'Storage and media',
    'Gallery, media folder',
    Icons.perm_media_outlined,
  ),
  connection(
    'Connection',
    'This device, connect by address, background',
    Icons.wifi_tethering,
  ),
  help('Help', "What's new, troubleshooting, about", Icons.help_outline);

  const SettingsSection(this.title, this.subtitle, this.icon);

  final String title;
  final String subtitle;
  final IconData icon;

  /// The section named [name] in a route, or null.
  static SettingsSection? byName(String? name) =>
      values.where((s) => s.name == name).firstOrNull;
}

/// Settings, on every platform. A profile card and a list of sections,
/// each opening a page; on wide windows the list and the open section sit
/// side by side. See `docs/features/settings.md`.
///
/// [section] is the section from the route (`/settings/<section>`): on a
/// narrow window that section is shown as a page, on a wide one it is the
/// one selected.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.section});

  final SettingsSection? section;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SettingsSection _selected = widget.section ?? SettingsSection.appearance;

  @override
  Widget build(BuildContext context) {
    final wide = context.windowSize.showsTwoPanes;
    final section = widget.section;

    if (!wide && section != null) {
      return Scaffold(
        appBar: AppBar(title: Text(section.title)),
        body: SettingsSectionBody(section),
      );
    }

    if (!wide) {
      return Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: _SectionList(onOpen: (s) => unawaited(context.openSettings(s))),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 360,
            child: _SectionList(
              selected: _selected,
              onOpen: (s) => setState(() => _selected = s),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.xl,
                    Spacing.l,
                    Spacing.xl,
                    0,
                  ),
                  child: Text(
                    _selected.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                Expanded(
                  child: SettingsSectionBody(
                    _selected,
                    key: ValueKey(_selected),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The main settings list: the profile card, then the sections in two
/// groups.
class _SectionList extends StatelessWidget {
  const _SectionList({required this.onOpen, this.selected});

  final void Function(SettingsSection) onOpen;

  /// The highlighted section, on wide windows.
  final SettingsSection? selected;

  @override
  Widget build(BuildContext context) {
    Widget tile(SettingsSection s) => _SectionTile(
      section: s,
      selected: s == selected,
      onTap: () => onOpen(s),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Spacing.m,
            Spacing.s,
            Spacing.m,
            Spacing.xxl,
          ),
          children: [
            _ProfileCard(
              selected: selected == SettingsSection.profile,
              onTap: () => onOpen(SettingsSection.profile),
            ),
            const SizedBox(height: Spacing.m),
            _Group([
              tile(SettingsSection.appearance),
              tile(SettingsSection.notifications),
              tile(SettingsSection.media),
              tile(SettingsSection.connection),
            ]),
            const SizedBox(height: Spacing.m),
            _Group([tile(SettingsSection.help)]),
          ],
        ),
      ),
    );
  }
}

/// Tiles on one rounded surface, like the groups in other messengers'
/// settings.
class _Group extends StatelessWidget {
  const _Group(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card.filled(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: const RoundedRectangleBorder(borderRadius: Radii.largeAll),
    child: Column(mainAxisSize: MainAxisSize.min, children: children),
  );
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  final SettingsSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (section) {
      SettingsSection.appearance || SettingsSection.help => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      SettingsSection.notifications || SettingsSection.connection => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      _ => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    return ListTile(
      selected: selected,
      selectedTileColor: scheme.secondaryContainer.withValues(alpha: 0.6),
      leading: DecoratedBox(
        decoration: BoxDecoration(color: bg, borderRadius: Radii.mediumAll),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s),
          child: Icon(section.icon, color: fg, size: 22),
        ),
      ),
      title: Text(section.title),
      subtitle: Text(section.subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// Your avatar and name at the top, opening the profile; the QR button
/// shows your code directly.
class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: HiveBoxes.settingsBox.listenable(
        keys: [SettingsKeys.displayName],
      ),
      builder: (context, box, _) {
        final name =
            box.get(SettingsKeys.displayName, defaultValue: 'AirChatUser')
                as String;
        return _Group([
          ListTile(
            selected: selected,
            selectedTileColor: theme.colorScheme.secondaryContainer.withValues(
              alpha: 0.6,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: Spacing.l,
              vertical: Spacing.s,
            ),
            leading: PeerAvatar(name: name, radius: 28),
            title: Text(
              name,
              style: theme.textTheme.titleLarge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: const Text('Shown to devices on the network'),
            trailing: IconButton(
              tooltip: 'My QR code',
              icon: Icon(Icons.qr_code_2, color: theme.colorScheme.primary),
              onPressed: () => unawaited(showMyCodeSheet(context, ref)),
            ),
            onTap: onTap,
          ),
        ]);
      },
    );
  }
}
