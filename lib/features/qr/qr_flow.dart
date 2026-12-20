import 'dart:async';
import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/send_files.dart' show isDesktop;
import 'package:airchat/features/qr/contact_code.dart';
import 'package:airchat/features/qr/use_contact_code.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Whether this platform can scan codes with a camera. Windows and Linux
/// can only show their own code.
bool get canScanCodes =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

/// This device's code: id, name, current addresses, port and identity key.
Future<ContactCode> ownContactCode(WidgetRef ref) async {
  final settings = HiveBoxes.settingsBox;
  final connection = ref.read(connectionServiceProvider);
  return ContactCode(
    userId: settings.get(SettingsKeys.userId) as String,
    name:
        settings.get(SettingsKeys.displayName, defaultValue: 'AirChatUser')
            as String,
    hosts: await connection.localAddresses(),
    port: connection.tcpPort,
    publicKey: ref.read(deviceIdentityProvider).publicKey,
  );
}

/// Shows this device's QR code for another device to scan: a bottom sheet
/// on phones, a dialog on desktop.
Future<void> showMyCodeSheet(BuildContext context, WidgetRef ref) async {
  final code = await ownContactCode(ref);
  if (!context.mounted) return;
  if (isDesktop) {
    await showDialog<void>(
      context: context,
      builder: (context) => _MyCodeDialog(code: code),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Spacing.xl,
          0,
          Spacing.xl,
          Spacing.xl,
        ),
        child: _MyCode(code: code),
      ),
    ),
  );
}

class _MyCodeDialog extends StatelessWidget {
  const _MyCodeDialog({required this.code});

  final ContactCode code;

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: SingleChildScrollView(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: _MyCode(code: code),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}

/// The name, how to use the code, and the code.
class _MyCode extends StatelessWidget {
  const _MyCode({required this.code});

  final ContactCode code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(code.name, style: theme.textTheme.titleLarge),
        const SizedBox(height: Spacing.xs),
        Text(
          canScanCodes
              ? 'Scan this with AirChat on the other device (Nearby → '
                    'Scan code) to connect and verify each other.'
              : 'Scan this with AirChat on a phone (Nearby → Scan code) '
                    'to connect and verify each other.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Spacing.l),
        // Dark on white whatever the theme: scanners need the contrast.
        Container(
          padding: const EdgeInsets.all(Spacing.m),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: Radii.largeAll,
          ),
          child: QrImageView(
            data: code.encode(),
            size: 240,
            backgroundColor: Colors.white,
            semanticsLabel: 'QR code for ${code.name}',
          ),
        ),
        if (code.hosts.isEmpty) ...[
          const SizedBox(height: Spacing.m),
          Text(
            'This device has no network address right now, so the code '
            'can verify but not connect.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

/// Opens the camera, and acts on the code scanned: verifies the contact,
/// connects, and (with [openChat]) opens the chat.
Future<void> scanContactCode(
  BuildContext context,
  WidgetRef ref, {
  bool openChat = true,
}) async {
  final code = await context.scanCode();
  if (code == null || !context.mounted) return;
  final connection = ref.read(connectionServiceProvider);
  final handler = ContactCodeHandler(
    ownUserId: HiveBoxes.settingsBox.get(SettingsKeys.userId) as String,
    identities: ref.read(identityRepositoryProvider),
    ensurePeer: (id, name) =>
        ref.read(chatServiceProvider).ensurePeer(id, displayName: name),
    isConnected: (id) =>
        ref.read(connectionStateProvider).presenceOf(id) == Presence.connected,
    connect: connection.connectToAddress,
  );
  final result = await handler.use(code);
  if (!context.mounted) return;
  final message = switch (result.trust) {
    CodeTrust.ownCode => "That's this device's own code.",
    CodeTrust.mismatch =>
      "${code.name}'s code doesn't match the security key you have for "
          'them. Nothing was changed. Check Security code in the chat.',
    CodeTrust.changeAccepted when result.connected =>
      "${code.name}'s new key is accepted and verified.",
    CodeTrust.verified when result.connected =>
      '${code.name} is connected and verified.',
    _ =>
      '${code.name} is verified. They will connect when both devices are '
          'on the same network.',
  };
  SnackbarUtil.show(context, message: message);
  if (openChat &&
      (result.trust == CodeTrust.verified ||
          result.trust == CodeTrust.changeAccepted)) {
    await context.openChat(code.userId);
  }
}
