import 'dart:async';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/qr/qr_flow.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the safety number for the chat with [peerId], lets the user mark it
/// verified, and resolves a changed key.
Future<void> showSecurityCodeDialog(
  BuildContext context, {
  required String peerId,
  required String name,
}) => showDialog<void>(
  context: context,
  builder: (_) => _SecurityCodeDialog(peerId: peerId, name: name),
);

class _SecurityCodeDialog extends ConsumerWidget {
  const _SecurityCodeDialog({required this.peerId, required this.name});

  final String peerId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(peerIdentityProvider(peerId)).value;
    final repo = ref.read(identityRepositoryProvider);
    return AlertDialog(
      title: const Text('Security code'),
      content: SizedBox(
        width: 360,
        child: identity == null
            ? Text(
                'No security key from $name yet. It is exchanged the first '
                'time you connect while both devices run AirChat 1.2 or '
                'newer.',
              )
            : _Body(identity: identity, name: name),
      ),
      actions: [
        if (identity?.pendingKey != null)
          TextButton(
            onPressed: () async {
              await repo.acceptPending(peerId);
              await ref.read(connectionServiceProvider).connectToDevice(peerId);
            },
            child: const Text('Accept new key'),
          ),
        if (identity != null && identity.pendingKey == null)
          TextButton(
            onPressed: () =>
                repo.setVerified(peerId, verified: !identity.verified),
            child: Text(
              identity.verified ? 'Mark as not verified' : 'Mark as verified',
            ),
          ),
        if (identity != null)
          TextButton(
            onPressed: () async {
              final confirmed = await _confirmForget(context);
              if (confirmed) await repo.forget(peerId);
            },
            child: const Text('Forget key'),
          ),
        if (canScanCodes)
          TextButton(
            // Over the dialog, which then shows the new state.
            onPressed: () =>
                unawaited(scanContactCode(context, ref, openChat: false)),
            child: const Text('Scan code'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Future<bool> _confirmForget(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Forget security key?'),
          content: Text(
            'The next key $name presents will be trusted automatically. '
            'Only do this if $name reinstalled AirChat or moved to an older '
            'version.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Forget'),
            ),
          ],
        ),
      ) ??
      false;
}

class _Body extends ConsumerWidget {
  const _Body({required this.identity, required this.name});

  final PeerIdentityRow identity;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(deviceIdentityProvider).publicKey;
    final theme = Theme.of(context);
    final pending = identity.pendingKey;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pending != null) ...[
          Text(
            '$name now presents a different key. This happens when AirChat '
            'is reinstalled, but it can also mean someone is intercepting '
            'the connection. Compare the new code below with $name before '
            'accepting it.',
            style: TextStyle(color: theme.colorScheme.error),
          ),
          const SizedBox(height: 12),
        ] else
          Text(
            'Compare this code with the one on $name\'s device, in person or '
            'by phone. If they match, your messages go only to $name. In '
            'person, you can instead scan the QR code $name shows under '
            'Nearby → My code.',
          ),
        const SizedBox(height: 16),
        FutureBuilder<String>(
          future: safetyNumber(own, pending ?? identity.publicKey),
          builder: (context, snapshot) => SelectableText(
            snapshot.data ?? '…',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontFamily: 'monospace',
              letterSpacing: 1.5,
              height: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (pending == null)
          Row(
            children: [
              Icon(
                identity.verified ? Icons.verified_user : Icons.shield_outlined,
                color: identity.verified ? Colors.green : theme.disabledColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(identity.verified ? 'Verified' : 'Not verified'),
            ],
          ),
      ],
    );
  }
}
