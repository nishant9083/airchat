import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/home/widgets/connect_by_address_dialog.dart';
import 'package:airchat/features/home/widgets/empty_state.dart';
import 'package:airchat/features/qr/qr_flow.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Devices running AirChat on this network, with the discovery switch and
/// connect-by-address.
class NearbyList extends ConsumerWidget {
  const NearbyList({
    super.key,
    required this.query,
    required this.onOpen,
    required this.onStartDiscovery,
    required this.onStopDiscovery,
    this.error,
  });

  final String query;

  /// Opens the chat with a device; [name] is the name it announces.
  final void Function(String peerId, String name) onOpen;
  final VoidCallback onStartDiscovery;
  final VoidCallback onStopDiscovery;

  /// Why discovery failed to start, if it did.
  final String? error;

  Future<void> _connectByAddress(BuildContext context, WidgetRef ref) async {
    final peerId = await showConnectByAddressDialog(context);
    if (peerId == null) return;
    final name = ref.read(connectionStateProvider).discovered[peerId] ?? peerId;
    onOpen(peerId, name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final conn = ref.watch(connectionStateProvider);

    // Discovered devices, plus connected ones that aren't announcing (for
    // example connected by address on a network that blocks broadcasts).
    final devices = <String, String>{
      ...conn.discovered,
      for (final p in conn.connectedPeers) p.userId: p.name,
    };
    final q = query.trim().toLowerCase();
    final shown =
        devices.entries
            .where((e) => q.isEmpty || e.value.toLowerCase().contains(q))
            .toList()
          ..sort((a, b) {
            final byPresence = conn
                .presenceOf(a.key)
                .index
                .compareTo(conn.presenceOf(b.key).index);
            return byPresence != 0
                ? byPresence
                : a.value.toLowerCase().compareTo(b.value.toLowerCase());
          });

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s),
            child: SwitchListTile(
              shape: const RoundedRectangleBorder(borderRadius: Radii.largeAll),
              secondary: conn.discovering
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.wifi_tethering_off),
              title: const Text('Find devices'),
              subtitle: Text(
                conn.discovering
                    ? 'Looking for AirChat on this network'
                    : 'Off: others can still connect to you',
              ),
              value: conn.discovering,
              onChanged: (on) => on ? onStartDiscovery() : onStopDiscovery(),
            ),
          ),
        ),
        if (error != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.l,
                vertical: Spacing.s,
              ),
              child: Card(
                color: theme.colorScheme.errorContainer,
                child: ListTile(
                  leading: Icon(
                    Icons.error_outline,
                    color: theme.colorScheme.onErrorContainer,
                  ),
                  title: Text(
                    'Discovery could not start',
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                  subtitle: Text(
                    error!,
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                  trailing: TextButton(
                    onPressed: onStartDiscovery,
                    child: const Text('Retry'),
                  ),
                ),
              ),
            ),
          ),
        if (shown.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.devices_other,
              title: devices.isEmpty ? 'No devices found yet' : 'No matches',
              message: devices.isEmpty
                  ? 'Open AirChat on another device on the same Wi-Fi. If it '
                        "doesn't appear, the network may block discovery: "
                        'scan its code or connect by its address instead.'
                  : 'No device matches "$query".',
              action: devices.isEmpty
                  ? _ConnectActions(
                      onConnectByAddress: () => _connectByAddress(context, ref),
                    )
                  : null,
            ),
          )
        else ...[
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final MapEntry(key: id, value: name) = shown[i];
              final presence = conn.presenceOf(id);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.s),
                child: ListTile(
                  key: ValueKey(id),
                  shape: const RoundedRectangleBorder(
                    borderRadius: Radii.largeAll,
                  ),
                  leading: PeerAvatar(name: name, presence: presence),
                  title: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(presence.label),
                  trailing: const Icon(Icons.chat_bubble_outline),
                  onTap: () => onOpen(id, name),
                ),
              );
            },
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(Spacing.l),
              child: _ConnectActions(
                onConnectByAddress: () => _connectByAddress(context, ref),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Other ways to connect: show or scan a QR code, or type an address.
class _ConnectActions extends ConsumerWidget {
  const _ConnectActions({required this.onConnectByAddress});

  final VoidCallback onConnectByAddress;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    alignment: WrapAlignment.center,
    spacing: Spacing.s,
    runSpacing: Spacing.s,
    children: [
      if (canScanCodes)
        FilledButton.tonalIcon(
          onPressed: () => scanContactCode(context, ref),
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan code'),
        ),
      OutlinedButton.icon(
        onPressed: () => showMyCodeSheet(context, ref),
        icon: const Icon(Icons.qr_code_2),
        label: const Text('My code'),
      ),
      OutlinedButton.icon(
        onPressed: onConnectByAddress,
        icon: const Icon(Icons.lan_outlined),
        label: const Text('Connect by address'),
      ),
      TextButton.icon(
        onPressed: () => context.openTroubleshooter(),
        icon: const Icon(Icons.help_outline),
        label: Text(context.l10n.troubleOpen),
      ),
    ],
  );
}
