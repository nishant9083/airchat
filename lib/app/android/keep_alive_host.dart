import 'package:airchat/app/android/keep_alive.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';

/// Runs the [KeepAliveController] for the app's lifetime on Android.
/// Elsewhere it just shows [child].
class KeepAliveHost extends ConsumerStatefulWidget {
  const KeepAliveHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<KeepAliveHost> createState() => _KeepAliveHostState();
}

class _KeepAliveHostState extends ConsumerState<KeepAliveHost> {
  KeepAliveController? _controller;
  final List<VoidCallback> _disposers = [];

  @override
  void initState() {
    super.initState();
    if (!AndroidKeepAlive.supported) return;
    final settings = HiveBoxes.settingsBox.listenable(
      keys: [SettingsKeys.stayReachable],
    );
    final enabled = _Mapped(
      settings,
      () =>
          HiveBoxes.settingsBox.get(
                SettingsKeys.stayReachable,
                defaultValue: true,
              )
              as bool,
    );
    final peers = ref.read(connectionServiceProvider).connectedPeerIds;
    final count = _Mapped(peers, () => peers.value.length);
    _disposers.addAll([enabled.dispose, count.dispose]);
    _controller = KeepAliveController(
      keepAlive: AndroidKeepAlive(),
      enabled: enabled,
      connectedCount: count,
    )..start();
  }

  @override
  void dispose() {
    _controller?.dispose();
    for (final d in _disposers) {
      d();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A [ValueListenable] computed from another [Listenable].
class _Mapped<T> extends ChangeNotifier implements ValueListenable<T> {
  _Mapped(this._source, this._read) {
    _source.addListener(notifyListeners);
  }

  final Listenable _source;
  final T Function() _read;

  @override
  T get value => _read();

  @override
  void dispose() {
    _source.removeListener(notifyListeners);
    super.dispose();
  }
}
