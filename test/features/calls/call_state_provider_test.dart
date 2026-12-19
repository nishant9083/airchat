import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// A [ConnectionService] whose sends fail like an unreachable peer, and
/// which records what the call layer asks of it.
class _Unreachable extends ConnectionService {
  _Unreachable() : super(LanConnectionService());

  final calls = <String>[];

  @override
  Future<void> sendCallEnd(String userId, String id) async {
    calls.add('end $userId $id');
    throw StateError('Not connected to $userId');
  }

  @override
  Future<void> sendCallReject(String userId, {String? callId}) async {
    calls.add('reject $userId $callId');
    throw StateError('Not connected to $userId');
  }

  @override
  Future<void> endCallAudio() async => calls.add('audio off');

  @override
  void releaseCall(String userId) => calls.add('release $userId');
}

const _connected = CallMediaStatus(link: CallLink.connected, encrypted: true);
const _reconnecting = CallMediaStatus(
  link: CallLink.reconnecting,
  encrypted: true,
);

void main() {
  // The ringtone player talks to a platform channel (silently, in tests).
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> log;
  late CallStateProvider calls;

  CallStateProvider make({ConnectionService? connection}) => CallStateProvider(
    connection: connection,
    recordCall:
        (
          peer, {
          required id,
          required outgoing,
          duration,
          video = false,
        }) async => log.add(
          '$peer $id ${outgoing ? 'out' : 'in'} ${duration ?? 'missed'}',
        ),
    ringtones: false,
    ringTimeout: const Duration(milliseconds: 60),
    reconnectTimeout: const Duration(milliseconds: 60),
  );

  setUp(() {
    log = [];
    calls = make();
  });

  Future<void> wait() =>
      Future<void>.delayed(const Duration(milliseconds: 150));

  group('a call that loses its connection', () {
    setUp(() {
      calls
        ..startOutgoingCall('bob', 'c1')
        ..acceptCall()
        ..setMedia(_connected);
    });

    test('ends by itself when it does not come back', () async {
      calls.setMedia(_reconnecting);
      await wait();
      expect(calls.callState, CallState.ended);
      expect(calls.endReason, 'Call ended: connection lost');
      expect(log.single, startsWith('bob c1 out '));
      expect(log.single, isNot(endsWith('missed')), reason: 'it was answered');
    });

    test('carries on when it comes back in time', () async {
      calls.setMedia(_reconnecting);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      calls.setMedia(_connected);
      await wait();
      expect(calls.callState, CallState.inCall);
      expect(log, isEmpty);
    });

    test('tells the other side later and still turns the media off', () async {
      final connection = _Unreachable();
      final c = make(connection: connection)
        ..startOutgoingCall('bob', 'c2')
        ..acceptCall()
        ..setMedia(_connected)
        ..setMedia(_reconnecting);
      await wait();
      expect(c.callState, CallState.ended);
      expect(connection.calls, containsAllInOrder(['end bob c2', 'audio off']));
    });
  });

  test('a call whose media never started does not end by itself', () async {
    calls
      ..startOutgoingCall('bob', 'c1')
      ..acceptCall()
      ..setMedia(
        const CallMediaStatus(
          link: CallLink.failed,
          encrypted: true,
          error: 'Microphone access is turned off for AirChat',
        ),
      );
    await wait();
    expect(calls.callState, CallState.inCall);
  });

  test('an unanswered incoming call stops ringing and is missed', () async {
    calls.receiveIncomingCall('bob', 'c1');
    await wait();
    expect(calls.callState, CallState.ended);
    expect(calls.endReason, 'Missed call');
    expect(log, ['bob c1 in missed']);
  });

  test('an answered incoming call does not time out', () async {
    calls
      ..receiveIncomingCall('bob', 'c1')
      ..acceptCall();
    await wait();
    expect(calls.callState, CallState.inCall);
  });

  test('the next call is not cleared by the previous one ending', () async {
    calls
      ..startOutgoingCall('bob', 'c1')
      ..endCall()
      ..startOutgoingCall('bob', 'c2')
      ..acceptCall();
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(calls.callId, 'c2');
    expect(calls.currentCallUserId, 'bob');
  });

  group('hanging up while the other side is unreachable', () {
    test('still turns the microphone and camera off', () async {
      final connection = _Unreachable();
      final c = make(connection: connection)
        ..startOutgoingCall('bob', 'c1')
        ..acceptCall();
      final actions = CallActions(c, connection);
      await expectLater(actions.hangUp('bob'), throwsStateError);
      expect(connection.calls.last, 'audio off');
      expect(c.callState, CallState.ended);
    });

    test('declining too', () async {
      final connection = _Unreachable();
      final c = make(connection: connection)..receiveIncomingCall('bob', 'c1');
      final actions = CallActions(c, connection);
      await expectLater(actions.reject('bob'), throwsStateError);
      expect(connection.calls, contains('reject bob c1'));
      expect(connection.calls.last, 'audio off');
    });
  });
}
