import 'dart:async';
import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/home/widgets/connect_by_address_dialog.dart';
import 'package:airchat/features/home/widgets/scan_range_dialog.dart';
import 'package:airchat/features/qr/qr_flow.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart'
    show ServerStatus;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Which platform's tips to show; a parameter so tests can pick one.
enum TipPlatform {
  android,
  apple,
  windows,
  linux;

  static TipPlatform get current => Platform.isAndroid
      ? android
      : (Platform.isIOS || Platform.isMacOS)
      ? apple
      : Platform.isWindows
      ? windows
      : linux;
}

/// "Can't see a device?": live checks on this device (network, discovery,
/// devices found), what to check on both devices, and ways to connect
/// without discovery. See docs/features/troubleshooter.md.
class TroubleshootPage extends ConsumerStatefulWidget {
  const TroubleshootPage({super.key, this.loadAddresses, this.platform});

  /// This device's local addresses; defaults to the transport's.
  final Future<List<String>> Function()? loadAddresses;
  final TipPlatform? platform;

  @override
  ConsumerState<TroubleshootPage> createState() => _TroubleshootPageState();
}

class _TroubleshootPageState extends ConsumerState<TroubleshootPage> {
  late Future<List<String>> _addresses;

  @override
  void initState() {
    super.initState();
    _check();
  }

  void _check() {
    _addresses =
        widget.loadAddresses?.call() ??
        ref.read(connectionServiceProvider).localAddresses();
    unawaited(ref.read(connectionServiceProvider).checkServerNow());
  }

  Future<void> _connectByAddress() async {
    final peerId = await showConnectByAddressDialog(context);
    if (peerId != null && mounted) await context.openChat(peerId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final conn = ref.watch(connectionStateProvider);
    final found = {
      ...conn.discovered.keys,
      for (final p in conn.connectedPeers) p.userId,
    }.length;
    final platform = widget.platform ?? TipPlatform.current;
    final tips = [
      l10n.troubleTipSameNetwork,
      l10n.troubleTipSubnets,
      l10n.troubleTipIsolation,
      l10n.troubleTipVpn,
      l10n.troubleTipOpen,
      switch (platform) {
        TipPlatform.android => l10n.troubleTipAndroid,
        TipPlatform.apple => l10n.troubleTipApple,
        TipPlatform.windows => l10n.troubleTipWindows,
        TipPlatform.linux => l10n.troubleTipLinux,
      },
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.troubleTitle),
        actions: [
          IconButton(
            tooltip: l10n.troubleCheckAgain,
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_check),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: Spacing.m),
        children: [
          FutureBuilder(
            future: _addresses,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return _Check(
                  state: _State.waiting,
                  title: l10n.troubleChecking,
                );
              }
              final list = snap.data ?? const <String>[];
              return list.isEmpty
                  ? _Check(
                      state: _State.problem,
                      title: l10n.troubleNoNetwork,
                      detail: l10n.troubleNoNetworkFix,
                    )
                  : _Check(
                      state: _State.ok,
                      title: l10n.troubleOnNetwork,
                      detail: l10n.troubleAddresses(list.join(', ')),
                    );
            },
          ),
          ValueListenableBuilder(
            valueListenable: ref.read(connectionServiceProvider).serverStatus,
            builder: (context, status, _) {
              // Known once the server has been started (any status but
              // stopped).
              int port() => ref.read(connectionServiceProvider).lan.tcpPort;
              return switch (status) {
                // Not started yet (the home screen starts it).
                ServerStatus.stopped => const SizedBox.shrink(),
                ServerStatus.listening => _Check(
                  state: _State.ok,
                  title: l10n.troubleServerOk,
                  detail: l10n.troubleServerOkDetail(port()),
                ),
                ServerStatus.notListening => _Check(
                  state: _State.problem,
                  title: l10n.troubleServerProblem,
                  detail: l10n.troubleServerPortFix(port()),
                ),
                ServerStatus.notResponding => _Check(
                  state: _State.problem,
                  title: l10n.troubleServerProblem,
                  detail: l10n.troubleServerStuckFix,
                ),
              };
            },
          ),
          conn.discovering
              ? _Check(
                  state: _State.ok,
                  title: l10n.troubleDiscoveryOn,
                  detail: l10n.troubleFoundCount(found),
                )
              : _Check(
                  state: _State.problem,
                  title: l10n.troubleDiscoveryOff,
                  detail: l10n.troubleDiscoveryOffFix,
                ),
          const Divider(height: Spacing.xl),
          _Heading(l10n.troubleTipsTitle),
          for (final tip in tips)
            ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: Text(tip),
            ),
          const Divider(height: Spacing.xl),
          _Heading(l10n.troubleDirectTitle),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Text(l10n.troubleDirectBody),
          ),
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: Wrap(
              spacing: Spacing.s,
              runSpacing: Spacing.s,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => unawaited(_connectByAddress()),
                  icon: const Icon(Icons.lan_outlined),
                  label: Text(l10n.troubleConnectAddress),
                ),
                if (canScanCodes)
                  OutlinedButton.icon(
                    onPressed: () => scanContactCode(context, ref),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Text(l10n.troubleScanCode),
                  ),
                OutlinedButton.icon(
                  onPressed: () => showMyCodeSheet(context, ref),
                  icon: const Icon(Icons.qr_code_2),
                  label: Text(l10n.troubleShowCode),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(showScanRangeDialog(context)),
                  icon: const Icon(Icons.radar),
                  label: Text(l10n.troubleScanRange),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _State { waiting, ok, problem }

class _Check extends StatelessWidget {
  const _Check({required this.state, required this.title, this.detail});

  final _State state;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: switch (state) {
        _State.waiting => const SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        _State.ok => Icon(Icons.check_circle, color: scheme.primary),
        _State.problem => Icon(Icons.error, color: scheme.error),
      },
      title: Text(title),
      subtitle: detail == null ? null : Text(detail!),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Spacing.l,
      Spacing.s,
      Spacing.l,
      Spacing.s,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}
