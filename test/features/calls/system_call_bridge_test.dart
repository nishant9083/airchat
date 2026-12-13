import 'dart:async';

import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/system_call_bridge.dart';
import 'package:airchat/features/calls/system_call_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSystemUi implements SystemCallUi {
  final log = <String>[];
  // Closed in tearDown.
  // ignore: close_sinks
  final actionsIn = StreamController<SystemCallAction>.broadcast();

  @override
  Stream<SystemCallAction> get actions => actionsIn.stream;

  @override
  Future<void> showIncoming({
    required String callId,
    required String name,
    required bool video,
  }) async => log.add('show $callId $name${video ? ' video' : ''}');

  @override
  Future<void> connected(String callId) async => log.add('connected $callId');

  @override
  Future<void> end(String callId) async => log.add('end $callId');

  @override
  Future<void> setMuted(String callId, bool muted) async =>
      log.add('muted $callId $muted');
}

/// Records what the bridge asks for, and moves the call state the way the
/// real [CallActions] would.
class FakeControl implements CallControl {
  FakeControl(this.calls);

  final CallStateProvider calls;
  final log = <String>[];

  @override
  Future<void> accept(String peerId, {bool camera = true}) async {
    log.add('accept $peerId');
    calls.move(CallState.inCall);
  }

  @override
  Future<void> reject(String peerId) async {
    log.add('reject $peerId');
    calls.move(CallState.ended);
  }

  @override
  Future<void> hangUp(String peerId) async {
    log.add('hang up $peerId');
    calls.move(CallState.ended);
  }

  @override
  Future<void> setMuted(bool muted) async {
    log.add('mute $muted');
    calls.isMuted = muted;
    calls.notify();
  }
}

/// Changes the state without the ringtone and timers of the real methods.
extension on CallStateProvider {
  void notify() => setCallingScreen(isCallingScreenOpen);

  void move(CallState state) {
    callState = state;
    notify();
  }

  void ring(String peer, String id, {bool video = false}) {
    currentCallUserId = peer;
    callId = id;
    isVideo = video;
    move(CallState.ringing);
  }

  void clear() {
    currentCallUserId = null;
    callId = null;
    move(CallState.idle);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CallStateProvider calls;
  late FakeSystemUi ui;
  late FakeControl control;
  late SystemCallBridge bridge;
  late bool enabled;
  late bool foreground;
  late List<String> opened;

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    calls = CallStateProvider();
    ui = FakeSystemUi();
    control = FakeControl(calls);
    enabled = true;
    foreground = false;
    opened = [];
    bridge = SystemCallBridge(
      calls: calls,
      ui: ui,
      control: control,
      enabled: () => enabled,
      inForeground: () => foreground,
      nameOf: (peer) => 'Name of $peer',
      openCall: opened.add,
    )..start();
  });

  tearDown(() async {
    await bridge.dispose();
    await ui.actionsIn.close();
  });

  test('a call ringing in the background shows the system screen', () {
    calls.ring('p1', 'c1', video: true);
    expect(ui.log, ['show c1 Name of p1 video']);
    expect(bridge.shownCallId, 'c1');
    // Further changes while ringing don't show it again.
    calls.notify();
    expect(ui.log, hasLength(1));
  });

  test('not in the foreground, and not when turned off', () {
    foreground = true;
    calls.ring('p1', 'c1');
    expect(ui.log, isEmpty);
    calls.clear();

    foreground = false;
    enabled = false;
    calls.ring('p1', 'c2');
    expect(ui.log, isEmpty);
  });

  test('accepting in the system screen answers and opens the call', () async {
    calls.ring('p1', 'c1');
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.accept, 'c1'));
    await settle();
    expect(control.log, ['accept p1']);
    expect(opened, ['p1']);
    expect(ui.log.last, 'connected c1');
  });

  test('answering in the app marks the system call connected', () {
    calls.ring('p1', 'c1');
    calls.move(CallState.inCall);
    expect(ui.log, ['show c1 Name of p1', 'connected c1']);
  });

  test('declining rejects; ending a ringing call rejects too', () async {
    calls.ring('p1', 'c1');
    ui.actionsIn.add(
      const SystemCallAction(SystemCallActionType.decline, 'c1'),
    );
    await settle();
    expect(control.log, ['reject p1']);
    expect(ui.log.last, 'end c1');

    calls.clear();
    calls.ring('p1', 'c2');
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.end, 'c2'));
    await settle();
    expect(control.log.last, 'reject p1');
  });

  test('ending from the system screen hangs up an answered call', () async {
    calls.ring('p1', 'c1');
    calls.move(CallState.inCall);
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.end, 'c1'));
    await settle();
    expect(control.log, ['hang up p1']);
    expect(ui.log.last, 'end c1');
    expect(bridge.shownCallId, isNull);
  });

  test('the call ending anywhere removes the system screen once', () {
    calls.ring('p1', 'c1');
    calls.move(CallState.inCall);
    calls.move(CallState.ended);
    calls.clear();
    expect(ui.log.where((l) => l.startsWith('end')), ['end c1']);
  });

  test('a late end from the system does not end the next call', () async {
    calls.ring('p1', 'c1');
    calls.move(CallState.ended);
    calls.clear();
    // The system reports the end it was asked for, after a new call rang.
    calls.ring('p2', 'c2');
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.end, 'c1'));
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.accept, 'c1'));
    await settle();
    expect(control.log, isEmpty);
    expect(calls.callState, CallState.ringing);
  });

  test('actions for calls it never showed are ignored', () async {
    foreground = true;
    calls.ring('p1', 'c1');
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.end, 'c1'));
    await settle();
    expect(control.log, isEmpty);
  });

  test('mute follows both ways without echoing', () async {
    calls.ring('p1', 'c1');
    calls.move(CallState.inCall);

    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.mute, 'c1'));
    await settle();
    expect(control.log, ['mute true']);
    // The app's state changed, so the system is told, which is harmless:
    // its echo matches and isn't applied again.
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.mute, 'c1'));
    await settle();
    expect(control.log, ['mute true']);

    calls.isMuted = false;
    calls.notify();
    expect(ui.log.last, 'muted c1 false');
  });

  test('accept is only honoured while ringing', () async {
    calls.ring('p1', 'c1');
    calls.move(CallState.inCall);
    ui.actionsIn.add(const SystemCallAction(SystemCallActionType.accept, 'c1'));
    await settle();
    expect(control.log, isEmpty);
    expect(opened, isEmpty);
  });
}
