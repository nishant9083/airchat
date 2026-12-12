import 'dart:async';

import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Connects call-signalling events from the transport to [CallStateProvider].
///
/// Lives just under the providers so it exists for the whole app lifetime.
class CallEventListener extends StatefulWidget {
  const CallEventListener({super.key, required this.child});

  final Widget child;

  @override
  State<CallEventListener> createState() => _CallEventListenerState();
}

class _CallEventListenerState extends State<CallEventListener> {
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    ConnectionService.listenForCallEvents();
    _sub = ConnectionService.callEventsStream.listen(_onEvent);
  }

  Future<void> _onEvent(Map<String, dynamic> event) async {
    final calls = context.read<CallStateProvider>();
    switch (event['type']) {
      case 'call_invite':
        calls.receiveIncomingCall(
          event['from'] as String,
          event['id'] as String,
        );
      case 'call_accept':
        calls.acceptCall();
      case 'call_reject' || 'call_end':
        final userId = calls.currentCallUserId;
        final callId = calls.callId;
        final direction = calls.callDirection;
        // A late or duplicate end event can arrive after the call is gone.
        if (userId == null || callId == null || direction == null) return;
        await ConnectionService.updateCallDuration(
          userId,
          callId,
          calls.callState == CallState.inCall
              ? calls.formattedCallDuration
              : null,
          direction,
        );
        calls.endCall();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
