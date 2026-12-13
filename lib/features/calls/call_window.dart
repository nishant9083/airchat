import 'dart:async';
import 'dart:io';

import 'package:airchat/app/router.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

/// The floating call window that desktop voice calls use instead of the
/// full calling screen: who it's for and where it sits.
///
/// [CallWindowLayer] draws it; it hides itself when the call ends.
class CallWindow extends ChangeNotifier {
  CallPeer? _peer;

  /// Top-left corner, kept between calls. Null: bottom right.
  Offset? position;

  /// The call the window shows; null while hidden.
  CallPeer? get peer => _peer;

  void show(CallPeer peer) {
    _peer = peer;
    notifyListeners();
  }

  void hide() {
    if (_peer == null) return;
    _peer = null;
    notifyListeners();
  }

  /// Remembers where the user dragged it. No rebuild: the window already
  /// shows itself there.
  void moveTo(Offset offset) => position = offset;
}

final callWindowProvider = ChangeNotifierProvider<CallWindow>((ref) {
  final window = CallWindow();
  ref.listen(callStateProvider.select((c) => c.callState), (_, state) {
    if (state == CallState.idle || state == CallState.ended) window.hide();
  });
  return window;
});

/// Whether calls open the full calling screen: always on phones, and for
/// video calls everywhere. Desktop voice calls use the floating window.
bool callUsesFullScreen({required bool video}) =>
    Platform.isAndroid || Platform.isIOS || video;

/// Shows the call with [peer]: the calling screen or the floating window
/// (see [callUsesFullScreen]). Works from anywhere, including widgets above
/// the navigator, because it navigates through the router.
void presentCall(WidgetRef ref, CallPeer peer, {required bool video}) {
  ref.read(callStateProvider).setCallingScreen(true);
  if (callUsesFullScreen(video: video)) {
    unawaited(ref.read(routerProvider).push(AppRoutes.callOf(peer)));
  } else {
    ref.read(callWindowProvider).show(peer);
  }
}

/// Draws the [CallWindow] above every page. It has its own [Overlay] (for
/// tooltips) because it sits above the navigator; empty space passes taps
/// through to the app below.
class CallWindowLayer extends ConsumerWidget {
  const CallWindowLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(callWindowProvider.select((w) => w.peer != null));
    if (!shown) return const SizedBox.shrink();
    return Overlay(
      initialEntries: [OverlayEntry(builder: (_) => const _FloatingWindow())],
    );
  }
}

class _FloatingWindow extends ConsumerWidget {
  const _FloatingWindow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(callWindowProvider);
    final peer = window.peer;
    if (peer == null) return const SizedBox.shrink();
    return Stack(
      children: [
        DraggableOverlayPositioned(
          user: peer,
          position: window.position,
          onPositionChanged: window.moveTo,
          onClose: () {
            ref.read(callStateProvider).setCallingScreen(false);
            window.hide();
          },
        ),
      ],
    );
  }
}
