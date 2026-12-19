import 'dart:async';

import 'package:airchat/app/router.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/share/share_inbox.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens "Send to…" for each share another app hands to AirChat.
///
/// Starts the [ShareInbox] (on Android it asks the platform for shares that
/// arrived before the app was running) and shows one page per share as they
/// come. While the first-run welcome is still due (no name yet), shares wait
/// and open once it is done.
class ShareListener extends ConsumerStatefulWidget {
  const ShareListener({super.key, required this.child, this.welcomeDue});

  final Widget child;

  /// Whether the welcome flow is still due; tests replace it.
  final bool Function()? welcomeDue;

  @override
  ConsumerState<ShareListener> createState() => _ShareListenerState();
}

class _ShareListenerState extends ConsumerState<ShareListener> {
  StreamSubscription<void>? _sub;
  StreamSubscription<String>? _failedSub;
  late final _router = ref.read(routerProvider);
  late final _inbox = ref.read(shareInboxProvider);

  bool get _welcomeDue =>
      widget.welcomeDue?.call() ??
      ((HiveBoxes.settingsBox.get(SettingsKeys.displayName) as String?) ?? '')
          .trim()
          .isEmpty;

  @override
  void initState() {
    super.initState();
    _sub = _inbox.arrived.listen((_) => _show());
    _failedSub = _inbox.failed.listen(_showFailure);
    // After the welcome flow finishes, open what waited.
    _router.routerDelegate.addListener(_show);
    unawaited(_inbox.start().then((_) => _show()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _show() {
    if (!mounted || _welcomeDue) return;
    for (var c = _inbox.next(); c != null; c = _inbox.next()) {
      unawaited(_router.push(AppRoutes.share, extra: c));
    }
  }

  /// This widget sits above the app's navigator, so the message goes
  /// through the navigator's context.
  void _showFailure(String why) {
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text("Couldn't open the shared file: $why")),
    );
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_failedSub?.cancel());
    _router.routerDelegate.removeListener(_show);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
