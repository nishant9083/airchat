import 'dart:async';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/empty_state.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_log.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Settings → Connection → Connection log: this run's connection events,
/// newest first, to read or copy into a problem report. See
/// docs/features/settings.md.
class ConnectionLogPage extends ConsumerWidget {
  const ConnectionLogPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.read(connectionServiceProvider).connectionLog;
    return ValueListenableBuilder(
      valueListenable: log.entries,
      builder: (context, entries, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Connection log'),
          actions: [
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_outlined),
              onPressed: entries.isEmpty
                  ? null
                  : () => unawaited(_copy(context, log)),
            ),
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: entries.isEmpty ? null : log.clear,
            ),
          ],
        ),
        body: entries.isEmpty
            ? const EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Nothing yet',
                message:
                    'Connections, failed attempts and network changes since '
                    'AirChat started show up here.',
              )
            : ListView.builder(
                itemCount: entries.length,
                itemBuilder: (context, i) =>
                    ConnectionLogTile(entries[entries.length - 1 - i]),
              ),
      ),
    );
  }

  Future<void> _copy(BuildContext context, ConnectionLog log) async {
    await Clipboard.setData(ClipboardData(text: log.export()));
    if (context.mounted) {
      SnackbarUtil.show(context, message: 'Connection log copied');
    }
  }
}

/// One log entry: an icon for its kind, the text, and when.
class ConnectionLogTile extends StatelessWidget {
  const ConnectionLogTile(this.entry, {super.key, this.dense = false});

  final ConnectionLogEntry entry;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (entry.event) {
      ConnectionEvent.connected => (Icons.link, scheme.primary),
      ConnectionEvent.dropped => (Icons.link_off, scheme.onSurfaceVariant),
      ConnectionEvent.failed => (Icons.error_outline, scheme.error),
      ConnectionEvent.network => (Icons.swap_horiz, scheme.tertiary),
      ConnectionEvent.server => (Icons.dns_outlined, scheme.secondary),
    };
    final times = entry.repeat > 1 ? ' · ${entry.repeat} times' : '';
    return ListTile(
      dense: dense,
      leading: Icon(icon, color: color),
      title: Text(entry.text),
      subtitle: Text('${formatListTime(entry.at)}$times'),
      contentPadding: dense
          ? const EdgeInsets.symmetric(horizontal: Spacing.l)
          : null,
    );
  }
}
