import 'dart:async';
import 'dart:io';

import 'package:airchat/app/router.dart';
import 'package:airchat/features/calls/call_overlay_service.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Calls [peer]: sends the invite, then opens the calling screen (phones,
/// and video calls everywhere) or the floating call window (desktop voice
/// calls). Explains why if the peer isn't connected. A [video] call to a
/// 1.0/1.1 device becomes a voice call, and says so.
Future<void> startCall(
  BuildContext context,
  WidgetRef ref,
  CallPeer peer, {
  bool video = false,
}) async {
  final connection = ref.read(connectionServiceProvider);
  if (!connection.isConnected(peer.id)) {
    SnackbarUtil.show(
      context,
      message: '${peer.name} isn\'t connected. Calls need both devices online.',
    );
    return;
  }
  try {
    final id = DateTime.now().toIso8601String();
    final asVideo = video && connection.callsEncryptedWith(peer.id);
    ref.read(callStateProvider).startOutgoingCall(peer.id, id, video: asVideo);
    await connection.sendCallInvite(peer.id, id, video: asVideo);
    if (!context.mounted) return;
    if (video && !asVideo) {
      SnackbarUtil.show(
        context,
        message:
            '${peer.name} has an older AirChat without video. '
            'Calling with voice only.',
      );
    }
    if (Platform.isAndroid || Platform.isIOS || asVideo) {
      unawaited(context.openCall(peer));
    } else {
      DraggableOverlayService().showOverlay(
        peer,
        overlay: Overlay.of(context, rootOverlay: true),
      );
    }
  } on Exception catch (e) {
    if (context.mounted) {
      SnackbarUtil.show(context, message: 'Could not start the call: $e');
    }
  }
}
