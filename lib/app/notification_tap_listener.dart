import 'dart:async';

import 'package:airchat/app/desktop/desktop_tray.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/call_window.dart';
import 'package:airchat/features/home/open_chat_requests.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Acts on tapped notifications ([NotificationUtil.tapped]).
///
/// Every tap brings AirChat to the front (on desktop, also out of the
/// tray). A message notification then opens that chat; an incoming call
/// notification opens the call while it is still ringing. Taps that came
/// before the app was up (one that launched it) are handled on the first
/// frame. Nothing opens while the first-run welcome is still due.
class NotificationTapListener extends ConsumerStatefulWidget {
  const NotificationTapListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationTapListener> createState() =>
      _NotificationTapListenerState();
}

class _NotificationTapListenerState
    extends ConsumerState<NotificationTapListener> {
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = NotificationUtil.tapped.listen((_) => _handleTaps());
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleTaps());
  }

  void _handleTaps() {
    for (
      var t = NotificationUtil.nextTap();
      t != null;
      t = NotificationUtil.nextTap()
    ) {
      unawaited(_open(t));
    }
  }

  bool get _welcomeDue =>
      ((HiveBoxes.settingsBox.get(SettingsKeys.displayName) as String?) ?? '')
          .trim()
          .isEmpty;

  Future<void> _open(NotificationTarget target) async {
    await DesktopTray.instance?.show();
    final peerId = target.peerId;
    if (!mounted || peerId == null || _welcomeDue) return;
    switch (target.kind) {
      case NotificationKind.chat:
        _openChat(peerId);
      case NotificationKind.call:
        _openCall(peerId);
      case NotificationKind.open:
        break;
    }
  }

  void _openChat(String peerId) {
    final router = ref.read(routerProvider);
    final location = router.routerDelegate.currentConfiguration.uri.path;
    if (location == Uri.parse(AppRoutes.chatOf(peerId)).path) return;
    // The full calling screen stays; the chat opens after the call.
    if (location.startsWith('/call/')) return;
    if (location != AppRoutes.home) router.go(AppRoutes.home);
    ref.read(openChatRequestsProvider).open(peerId);
  }

  void _openCall(String peerId) {
    final calls = ref.read(callStateProvider);
    if (calls.currentCallUserId != peerId ||
        calls.callState != CallState.ringing ||
        calls.isCallingScreenOpen) {
      return;
    }
    final name =
        ref.read(connectionServiceProvider).peerName(peerId) ??
        'AirChat device';
    presentCall(
      ref,
      CallPeer(id: peerId, name: name),
      video: calls.isVideo,
    );
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
