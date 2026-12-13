import 'dart:async';

import 'package:airchat/app/android/keep_alive.dart';
import 'package:material_ui/material_ui.dart';

/// Android: suggests exempting AirChat from battery optimisation, which
/// otherwise can pause it in the background even with the foreground
/// service. Hidden once AirChat is exempt; re-checked when the user comes
/// back from the system settings.
class BatteryOptimizationTile extends StatefulWidget {
  const BatteryOptimizationTile({super.key, this.check, this.open});

  /// Overrides for tests.
  final Future<bool> Function()? check;
  final Future<void> Function()? open;

  @override
  State<BatteryOptimizationTile> createState() =>
      _BatteryOptimizationTileState();
}

class _BatteryOptimizationTileState extends State<BatteryOptimizationTile>
    with WidgetsBindingObserver {
  bool _exempt = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    bool exempt;
    try {
      exempt =
          await (widget.check ??
              () => AndroidKeepAlive.ignoringBatteryOptimizations)();
    } catch (_) {
      exempt = true; // Can't tell: don't nag.
    }
    if (mounted && exempt != _exempt) setState(() => _exempt = exempt);
  }

  @override
  Widget build(BuildContext context) {
    if (_exempt) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.battery_alert_outlined),
      title: const Text('Battery optimisation is on'),
      subtitle: const Text(
        'Android may pause AirChat in the background. Tap, then choose '
        '"All apps", AirChat and "Don\'t optimise".',
      ),
      onTap: () =>
          unawaited((widget.open ?? AndroidKeepAlive.openBatterySettings)()),
    );
  }
}
