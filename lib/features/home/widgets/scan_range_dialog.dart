import 'dart:async';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/discovery/address_range.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// "Scan network range": asks every address in a range whether AirChat
/// runs there, for devices on other subnets of a large network that
/// discovery can't see. See docs/transport/discovery.md#scanning.
Future<void> showScanRangeDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const ScanRangeDialog());

class ScanRangeDialog extends ConsumerStatefulWidget {
  const ScanRangeDialog({super.key});

  @override
  ConsumerState<ScanRangeDialog> createState() => _ScanRangeDialogState();
}

class _ScanRangeDialogState extends ConsumerState<ScanRangeDialog> {
  final _range = TextEditingController();
  List<String> _suggestions = const [];
  String? _error;
  final Set<String> _connecting = {};

  late final ConnectionService _connection = ref.read(
    connectionServiceProvider,
  );

  @override
  void initState() {
    super.initState();
    if (_connection.scan.value case final s? when !s.done) {
      _range.text = s.range.label;
    }
    unawaited(_suggest());
  }

  /// The /22 around each of this device's addresses: often the
  /// neighbouring subnets of an office network.
  Future<void> _suggest() async {
    final own = await _connection.localAddresses();
    final out = <String>{};
    for (final a in own) {
      final parts = a.split('.');
      if (parts.length != 4) continue;
      final third = int.tryParse(parts[2]) ?? 0;
      out.add('${parts[0]}.${parts[1]}.${third & 0xFC}.0/22');
    }
    if (!mounted) return;
    setState(() => _suggestions = out.toList());
    if (_range.text.isEmpty && out.isNotEmpty) _range.text = out.first;
  }

  @override
  void dispose() {
    _range.dispose();
    super.dispose();
  }

  void _start() {
    final AddressRange range;
    try {
      range = AddressRange.parse(_range.text);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() => _error = null);
    unawaited(
      _connection.scanRange(range).catchError((Object e) {
        if (mounted) {
          setState(() => _error = e is StateError ? e.message : '$e');
        }
      }),
    );
  }

  Future<void> _connect(String peerId, String name) async {
    setState(() => _connecting.add(peerId));
    try {
      await _connection.connectToDevice(peerId);
      await ref.read(chatServiceProvider).ensurePeer(peerId, displayName: name);
    } finally {
      if (mounted) setState(() => _connecting.remove(peerId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Scan network range'),
      content: SizedBox(
        width: 420,
        child: ValueListenableBuilder<ScanProgress?>(
          valueListenable: _connection.scan,
          builder: (context, scan, _) {
            final running = scan != null && !scan.done;
            final conn = ref.watch(connectionStateProvider);
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Asks every address in the range whether AirChat is '
                    'running there, for devices on other parts of a large '
                    'network. Only devices with AirChat open and discovery '
                    'on answer. Some company networks treat scans as '
                    'suspicious, so scan only ranges you know.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _range,
                    enabled: !running,
                    decoration: InputDecoration(
                      labelText: 'Range',
                      hintText: '10.20.0.0/22, 10.20.1.10-200 or 10.20.1',
                      errorText: _error,
                      errorMaxLines: 3,
                    ),
                    onSubmitted: (_) => running ? null : _start(),
                  ),
                  if (_suggestions.isNotEmpty && !running) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final s in _suggestions)
                          ActionChip(
                            label: Text(s),
                            onPressed: () => setState(() => _range.text = s),
                          ),
                      ],
                    ),
                  ],
                  if (scan != null) ...[
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: scan.done || scan.total == 0
                          ? 1
                          : scan.sent / scan.total,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      running
                          ? 'Asked ${scan.sent} of ${scan.total} in '
                                '${scan.range.label}'
                          : scan.cancelled
                          ? 'Stopped. ${_foundText(scan)}'
                          : 'Done. ${_foundText(scan)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    for (final MapEntry(key: id, value: name)
                        in scan.found.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.devices_outlined),
                        title: Text(name),
                        trailing: conn.presenceOf(id) == Presence.connected
                            ? const Text('Connected')
                            : TextButton(
                                onPressed: _connecting.contains(id)
                                    ? null
                                    : () => unawaited(_connect(id, name)),
                                child: const Text('Connect'),
                              ),
                      ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        ValueListenableBuilder<ScanProgress?>(
          valueListenable: _connection.scan,
          builder: (context, scan, _) => scan != null && !scan.done
              ? TextButton(
                  onPressed: _connection.cancelScan,
                  child: const Text('Stop'),
                )
              : TextButton(onPressed: _start, child: const Text('Scan')),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  static String _foundText(ScanProgress scan) => switch (scan.found.length) {
    0 => 'No AirChat devices answered.',
    1 => 'Found 1 device.',
    final n => 'Found $n devices.',
  };
}
