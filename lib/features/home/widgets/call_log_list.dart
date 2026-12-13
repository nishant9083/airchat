import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/start_call.dart';
import 'package:airchat/features/home/widgets/empty_state.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Call history, newest first. Tap a row to open the chat, or the phone
/// button to call back.
class CallLogList extends ConsumerWidget {
  const CallLogList({super.key, required this.query, required this.onOpen});

  final String query;
  final void Function(String peerId) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(callLogProvider);
    final conn = ref.watch(connectionStateProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return log.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load calls',
        message: '$e',
      ),
      data: (all) {
        final q = query.trim().toLowerCase();
        final shown = [
          for (final e in all)
            if (q.isEmpty || e.peer.displayName.toLowerCase().contains(q)) e,
        ];
        if (shown.isEmpty) {
          return EmptyState(
            icon: Icons.call_outlined,
            title: all.isEmpty ? 'No calls yet' : 'No matches',
            message: all.isEmpty
                ? 'Voice calls with connected devices show up here.'
                : 'No call matches "$query".',
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s),
          itemCount: shown.length,
          itemBuilder: (context, i) {
            final (:call, :peer) = shown[i];
            final missed =
                call.callDuration == null || call.callDuration!.isEmpty;
            final (icon, label) = switch ((call.outgoing, missed)) {
              (true, true) => (Icons.call_made, 'Not answered'),
              (true, false) => (
                Icons.call_made,
                'Outgoing · ${call.callDuration}',
              ),
              (false, true) => (Icons.call_missed, 'Missed'),
              (false, false) => (
                Icons.call_received,
                'Incoming · ${call.callDuration}',
              ),
            };
            final color = missed && !call.outgoing
                ? scheme.error
                : scheme.onSurfaceVariant;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s),
              child: ListTile(
                shape: const RoundedRectangleBorder(
                  borderRadius: Radii.largeAll,
                ),
                onTap: () => onOpen(peer.id),
                leading: PeerAvatar(
                  name: peer.displayName,
                  presence: conn.presenceOf(peer.id),
                ),
                title: Text(
                  peer.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Row(
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: Spacing.xs),
                    Flexible(
                      child: Text(
                        '$label · ${formatListTime(call.createdAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: 'Call ${peer.displayName}',
                  icon: const Icon(Icons.call_outlined),
                  onPressed: () => startCall(
                    context,
                    ref,
                    CallPeer(id: peer.id, name: peer.displayName),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
