import 'dart:async';

import 'package:airchat/app/router.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/system_call_bridge.dart';
import 'package:airchat/features/calls/system_call_ui.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Connects call-signalling events from the transport to [CallStateProvider],
/// and the call state to the phone's own call screen ([SystemCallBridge]).
///
/// Lives at the top of the widget tree so it exists for the whole app lifetime.
class CallEventListener extends ConsumerStatefulWidget {
  const CallEventListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CallEventListener> createState() => _CallEventListenerState();
}

class _CallEventListenerState extends ConsumerState<CallEventListener> {
  StreamSubscription<Map<String, dynamic>>? _sub;
  StreamSubscription<CallMediaStatus?>? _mediaSub;
  SystemCallBridge? _system;
  CallKitSystemCallUi? _systemUi;

  @override
  void initState() {
    super.initState();
    ref.read(connectionServiceProvider).listenForCallEvents();
    _sub = ref.read(connectionServiceProvider).callEvents.listen(_onEvent);
    _mediaSub = ref
        .read(connectionServiceProvider)
        .callStatus
        .listen((s) => ref.read(callStateProvider).setMedia(s));
    if (CallKitSystemCallUi.supported) {
      final ui = _systemUi = CallKitSystemCallUi();
      _system = SystemCallBridge(
        calls: ref.read(callStateProvider),
        ui: ui,
        control: ref.read(callActionsProvider),
        enabled: () =>
            HiveBoxes.settingsBox.get(
                  SettingsKeys.systemCallScreen,
                  defaultValue: true,
                )
                as bool,
        inForeground: () =>
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
        nameOf: _nameOf,
        openCall: (peerId) => unawaited(
          ref
              .read(routerProvider)
              .push(
                AppRoutes.callOf(CallPeer(id: peerId, name: _nameOf(peerId))),
              ),
        ),
      )..start();
    }
  }

  String _nameOf(String peerId) =>
      ref.read(connectionServiceProvider).peerName(peerId) ?? 'AirChat device';

  Future<void> _onEvent(Map<String, dynamic> event) async {
    final calls = ref.read(callStateProvider);
    switch (event['type']) {
      case 'call_invite':
        calls.receiveIncomingCall(
          event['from'] as String,
          event['id'] as String,
          video: event['video'] == true,
        );
      case 'call_accept':
        calls.acceptCall();
      case 'call_reject' || 'call_end':
        // A late or duplicate end event can arrive after the call is gone.
        if (calls.currentCallUserId == null ||
            calls.currentCallUserId != event['from']) {
          return;
        }
        await calls.recordCallLog();
        calls.endCall();
      case 'call_peer_lost':
        await _onPeerLost(event['from'] as String, event['id'] as String?);
    }
  }

  /// How long a dropped connection may take to come back before a call
  /// that is still ringing gives up.
  static const peerLostGrace = Duration(seconds: 3);

  /// The connection to the other device dropped. A ringing call (either
  /// way) can't be answered any more, so it stops; a call in progress
  /// keeps trying to reconnect (see CallStateProvider.reconnectTimeout).
  Future<void> _onPeerLost(String peerId, String? id) async {
    await Future<void>.delayed(peerLostGrace);
    if (!mounted) return;
    final calls = ref.read(callStateProvider);
    final connection = ref.read(connectionServiceProvider);
    if (calls.currentCallUserId != peerId || calls.callId != id) return;
    if (connection.isConnected(peerId)) return;
    switch (calls.callState) {
      case CallState.ringing:
        await calls.recordCallLog();
        calls.endCall(reason: 'Missed call');
      case CallState.calling:
        await calls.recordCallLog();
        calls.endCall(reason: '${_nameOf(peerId)} is no longer reachable');
        if (id != null) await connection.sendCallEnd(peerId, id);
        await connection.endCallAudio();
      case CallState.inCall || CallState.idle || CallState.ended:
        break;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _mediaSub?.cancel();
    unawaited(_system?.dispose());
    unawaited(_systemUi?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
