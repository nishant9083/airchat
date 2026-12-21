import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/settings/connection_log_page.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Contact info → Connection: whether AirChat reconnects to this device by
/// itself, where it reached it, and what happened lately. See
/// docs/features/chat.md#contact-info.
class ContactConnection extends ConsumerWidget {
  const ContactConnection({super.key, required this.peerId});

  final String peerId;

  /// Recent events shown; the rest are in the connection log.
  static const recentEvents = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final conn = ref.watch(connectionStateProvider);
    final connection = ref.read(connectionServiceProvider);
    final peer = ref.watch(peerProvider(peerId)).value;
    final addresses =
        ref.watch(peerAddressesProvider(peerId)).value ??
        const <PeerAddressRow>[];
    final connected = conn.presenceOf(peerId) == Presence.connected;
    final connecting = conn.isConnecting(peerId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.sync),
          title: const Text('Connect automatically'),
          subtitle: const Text(
            'Reconnect whenever this device can be reached, also after a '
            'network change',
          ),
          value: peer?.autoConnect ?? true,
          onChanged: peer == null
              ? null
              : (on) => ref
                    .read(peerRepositoryProvider)
                    .setAutoConnect(peerId, on: on),
        ),
        if (conn.isBehindNat(peerId))
          const ListTile(
            leading: Icon(Icons.router_outlined),
            title: Text('Behind a router'),
            subtitle: Text(
              'This device can\'t reach it directly. It connects to this '
              'device by itself whenever it can, so keep AirChat running '
              'here.',
            ),
          ),
        ListTile(
          leading: const Icon(Icons.lan_outlined),
          title: const Text('Known addresses'),
          subtitle: Text(
            addresses.isEmpty
                ? 'None yet: saved after each connection'
                : addresses
                      .map(
                        (a) =>
                            '${a.host}:${a.port} · '
                            '${formatListTime(a.lastSuccessAt)}'
                            '${a.source == 'incoming' ? ' (it connected)' : ''}',
                      )
                      .join('\n'),
          ),
          trailing: connected
              ? null
              : TextButton(
                  onPressed: connecting || addresses.isEmpty
                      ? null
                      : () => connection.connectNow(peerId),
                  child: Text(connecting ? 'Connecting…' : 'Try now'),
                ),
        ),
        ValueListenableBuilder(
          valueListenable: connection.connectionLog.entries,
          builder: (context, _, _) {
            final recent = connection.connectionLog.forPeer(
              peerId,
              limit: recentEvents,
            );
            if (recent.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.l,
                    Spacing.s,
                    Spacing.l,
                    0,
                  ),
                  child: Text(
                    'Recently',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final e in recent) ConnectionLogTile(e, dense: true),
              ],
            );
          },
        ),
      ],
    );
  }
}
