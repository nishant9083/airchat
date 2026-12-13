import 'dart:async';
import 'dart:io';

import 'package:airchat/data/providers.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Connects to a device by IP address, for networks where discovery
/// doesn't get through (guest Wi-Fi, some routers, different subnets).
///
/// Shows this device's own addresses so the other person can type them
/// instead. Returns the connected peer's id, or null if cancelled.
Future<String?> showConnectByAddressDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder: (_) => const _ConnectByAddressDialog(),
    );

class _ConnectByAddressDialog extends ConsumerStatefulWidget {
  const _ConnectByAddressDialog();

  @override
  ConsumerState<_ConnectByAddressDialog> createState() =>
      _ConnectByAddressDialogState();
}

class _ConnectByAddressDialogState
    extends ConsumerState<_ConnectByAddressDialog> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '40402');
  final _formKey = GlobalKey<FormState>();
  List<String> _ownAddresses = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(connectionServiceProvider).localAddresses().then((a) {
        if (mounted) setState(() => _ownAddresses = a);
      }),
    );
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final peerId = await ref
          .read(connectionServiceProvider)
          .connectToAddress(_host.text.trim(), int.parse(_port.text.trim()));
      await ref
          .read(chatServiceProvider)
          .ensurePeer(
            peerId,
            displayName: ref.read(connectionServiceProvider).peerName(peerId),
          );
      if (mounted) Navigator.of(context).pop(peerId);
    } on SocketException {
      _fail(
        'No device answered at that address. Check the address and '
        'that AirChat is open on the other device.',
      );
    } on TimeoutException {
      _fail(
        'The device answered but didn\'t finish connecting. Is it '
        'running AirChat?',
      );
    } catch (_) {
      _fail(
        'The connection was refused. If this contact\'s security key '
        'changed, check the security code in the chat.',
      );
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final port = ref.read(connectionServiceProvider).tcpPort;
    return AlertDialog(
      title: const Text('Connect by address'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Use this when a device on the same network doesn\'t show '
                'up by itself.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _host,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'IP address',
                  hintText: '192.168.1.20',
                ),
                validator: (v) =>
                    (v == null || InternetAddress.tryParse(v.trim()) == null)
                    ? 'Enter an IP address like 192.168.1.20'
                    : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _port,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port'),
                validator: (v) {
                  final n = int.tryParse(v?.trim() ?? '');
                  return (n == null || n <= 0 || n > 65535)
                      ? 'Enter a port between 1 and 65535'
                      : null;
                },
                onFieldSubmitted: (_) => _connect(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 16),
              Text('This device', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              if (_ownAddresses.isEmpty)
                Text(
                  'Not connected to a network',
                  style: theme.textTheme.bodySmall,
                )
              else
                for (final a in _ownAddresses)
                  SelectableText(
                    '$a  port $port',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Connect'),
        ),
      ],
    );
  }
}
