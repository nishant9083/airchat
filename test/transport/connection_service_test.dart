import 'dart:async';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/features/chat/typing.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

import 'lan/fake_peer.dart';

class FakeAudio implements CallMedia {
  final calls = <String>[];
  // Lives as long as the test process; nothing to clean up.
  // ignore: close_sinks
  final statusOut = StreamController<CallMediaStatus>.broadcast();

  @override
  Stream<CallMediaStatus> get status => statusOut.stream;

  /// When set, start() fails like a refused microphone.
  bool failStart = false;
  final signals = <Map<String, dynamic>>[];

  @override
  Future<void> start(CallMediaStart call) async {
    if (failStart) throw StateError('Microphone permission not granted');
    calls.add(
      'start ${call.peerIp} ${call.initiator ? 'caller' : 'callee'} '
      '${call.callId}${call.video ? ' video camera=${call.camera}' : ''}',
    );
  }

  @override
  Future<void> setCamera(bool on) async => calls.add('camera $on');

  @override
  Future<void> switchCamera() async => calls.add('switch camera');

  @override
  MediaStream? get localStream => null;

  @override
  MediaStream? get remoteStream => null;

  @override
  Future<void> onSignal(String peerId, Map<String, dynamic> signal) async =>
      signals.add(signal);

  @override
  Future<void> onPeerReconnected(String peerId) async =>
      calls.add('reconnected $peerId');

  @override
  Future<void> setMuted(bool muted) async => calls.add('muted $muted');

  @override
  Future<void> setSpeaker(bool on) async => calls.add('speaker $on');

  @override
  Future<void> stop() async => calls.add('stop');
}

/// [ConnectionService] over two real transports on loopback: lookups, sends
/// and call signalling.
void main() {
  late Directory root;
  late ConnectionService alice;
  late ConnectionService bob;
  late FakeAudio aliceAudio;
  late FakeAudio bobAudio;

  Future<ConnectionService> device(String id, FakeAudio audio) async {
    final lan = LanConnectionService()
      ..userId = id
      ..name = id
      ..tcpPort = await freePort()
      ..receivedFilesDir = (() async => root.path)
      ..trust = MemoryPeerTrust();
    final service = ConnectionService(lan, audio: audio)
      ..configureSecurity(
        identity: await DeviceIdentity.generate(),
        trust: MemoryPeerTrust(),
      );
    await lan.startServer();
    return service;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('airchat_conn_');
    aliceAudio = FakeAudio();
    bobAudio = FakeAudio();
    alice = await device('alice', aliceAudio);
    bob = await device('bob', bobAudio);
    await alice.connectToAddress('127.0.0.1', bob.lan.tcpPort);
    await waitForConnected(bob.lan, 'alice');
    await waitForConnected(alice.lan, 'bob');
  });

  tearDown(() async {
    await alice.dispose();
    await bob.dispose();
    await alice.lan.stopServer();
    await bob.lan.stopServer();
    await root.delete(recursive: true);
  });

  test('connection state and names come from the transport', () {
    expect(alice.isConnected('bob'), isTrue);
    expect(alice.connectedPeerIds.value, contains('bob'));
    expect(alice.protocolOf('bob'), 2);
    expect(alice.peerName('bob'), 'bob', reason: 'listed after connecting');
    expect(alice.peerName('nobody'), isNull);
  });

  test('sending to a peer that is not connected fails clearly', () {
    expect(
      alice.sendMessage('m1', 'nobody', 'hi', 'message'),
      throwsA(isA<StateError>()),
    );
    expect(
      alice.sendFile('f1', 'nobody', '/x', 'x'),
      throwsA(isA<StateError>()),
    );
  });

  test('messages arrive on the other side', () async {
    final got = bob.messageEvents.first;
    await alice.sendMessage('m1', 'bob', 'hello', 'message');
    expect((await got)['message'], 'hello');
  });

  test('invite, accept and end become call events and start audio', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    // Calling it twice must not duplicate events.
    bob.listenForCallEvents();

    final bobEvents = <String>[];
    final aliceEvents = <String>[];
    final subs = [
      bob.callEvents.listen((e) => bobEvents.add('${e['type']}:${e['from']}')),
      alice.callEvents.listen(
        (e) => aliceEvents.add('${e['type']}:${e['from']}'),
      ),
    ];
    addTearDown(() async {
      for (final s in subs) {
        await s.cancel();
      }
    });

    await alice.sendCallInvite('bob', 'c1');
    await waitUntil(() => bobEvents.isNotEmpty, 'invite');
    expect(bobEvents, ['call_invite:alice']);
    expect(aliceEvents, ['call_outgoing:bob']);

    await bob.sendCallAccept('alice');
    await waitUntil(() => aliceEvents.length == 2, 'accept');
    expect(aliceEvents.last, 'call_accept:bob');
    // Both use the invite's id; the caller is the one that sends the offer.
    expect(bobAudio.calls, ['start 127.0.0.1 callee c1']);
    await waitUntil(() => aliceAudio.calls.isNotEmpty, 'caller audio');
    expect(aliceAudio.calls, ['start 127.0.0.1 caller c1']);

    // Mute and speaker go to the active call's media.
    await alice.setCallMuted(true);
    await alice.setCallSpeaker(true);
    expect(aliceAudio.calls.sublist(1), ['muted true', 'speaker true']);

    await alice.sendCallEnd('bob', 'c1');
    await waitUntil(() => bobEvents.length == 3, 'end');
    expect(bobEvents.last, 'call_end:alice');
    expect(bobAudio.calls.last, 'stop');
  });

  test('call signals reach the media, not the chat', () async {
    bob.listenForCallEvents();
    final chatMessages = <Map<String, dynamic>>[];
    final sub = bob.messageEvents.listen(chatMessages.add);
    addTearDown(sub.cancel);
    await alice.lan.sendAction('bob', {
      'type': 'call_signal',
      'call': 'c9',
      'kind': 'offer',
      'sdp': 'v=0',
    });
    await waitUntil(() => bobAudio.signals.isNotEmpty, 'signal');
    expect(bobAudio.signals.single['kind'], 'offer');
    expect(bobAudio.signals.single['from'], 'alice');
  });

  test('the call status follows the media and clears at the end', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final statuses = <CallMediaStatus?>[];
    final sub = bob.callStatus.listen(statuses.add);
    addTearDown(sub.cancel);

    await alice.sendCallInvite('bob', 'c2');
    await waitUntil(() => bob.currentCallStatus == null, 'idle');
    await bob.sendCallAccept('alice');
    expect(statuses.first, const CallMediaStatus.connecting(encrypted: true));

    bobAudio.statusOut.add(
      const CallMediaStatus(
        link: CallLink.connected,
        encrypted: true,
        quality: CallQuality.good,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(bob.currentCallStatus?.quality, CallQuality.good);

    await bob.endCallAudio();
    expect(bob.currentCallStatus, isNull);
    expect(statuses.last, isNull);
  });

  test('a media failure becomes a failed status, not an error', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    bobAudio.failStart = true;
    await alice.sendCallInvite('bob', 'c3');
    await waitUntil(() => true, 'noop');
    await bob.sendCallAccept('alice');
    final status = bob.currentCallStatus!;
    expect(status.link, CallLink.failed);
    expect(status.error, 'Microphone access is turned off for AirChat');
  });

  test('a video call: both sides know, the callee may answer without '
      'its camera, camera controls reach the media', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final invite = bob.callEvents.firstWhere((e) => e['type'] == 'call_invite');
    final outgoing = alice.callEvents.firstWhere(
      (e) => e['type'] == 'call_outgoing',
    );
    await alice.sendCallInvite('bob', 'v1', video: true);
    expect((await invite)['video'], isTrue);
    expect((await outgoing)['video'], isTrue);

    await bob.sendCallAccept('alice', camera: false);
    expect(bobAudio.calls, ['start 127.0.0.1 callee v1 video camera=false']);
    expect(
      bob.currentCallStatus,
      const CallMediaStatus.connecting(encrypted: true, video: true),
    );
    await waitUntil(() => aliceAudio.calls.isNotEmpty, 'caller media');
    expect(aliceAudio.calls, ['start 127.0.0.1 caller v1 video camera=true']);

    await alice.setCallCamera(false);
    await alice.switchCallCamera();
    expect(aliceAudio.calls.sublist(1), ['camera false', 'switch camera']);
  });

  test('a voice invite stays voice', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final invite = bob.callEvents.firstWhere((e) => e['type'] == 'call_invite');
    await alice.sendCallInvite('bob', 'v2');
    expect((await invite)['video'], isFalse);
    await bob.sendCallAccept('alice');
    expect(bobAudio.calls, ['start 127.0.0.1 callee v2']);
  });

  test('video falls back to voice with a 1.0/1.1 device', () async {
    bob.listenForCallEvents();
    final old = await FakePeer.connect(bob.lan.tcpPort, 'old');
    addTearDown(old.close);
    await waitUntil(() => bob.isConnected('old'), 'v1 peer connected');

    // An old device can't ask for video, even if a flag is forged.
    final invite = bob.callEvents.firstWhere((e) => e['type'] == 'call_invite');
    await old.sendSealed(FrameType.chatMessage, {
      'type': 'call',
      'message': '__CALL_INVITE__',
      'timestamp': 'o1',
      'video': true,
    });
    expect((await invite)['video'], isFalse);

    // And calling it with video sends a plain voice invite.
    final outgoing = bob.callEvents.firstWhere(
      (e) => e['type'] == 'call_outgoing',
    );
    await bob.sendCallInvite('old', 'o2', video: true);
    expect((await outgoing)['video'], isFalse);
  });

  test('typing reaches a v2 peer, from the real sender', () async {
    final got = bob.messageEvents.firstWhere((e) => e['type'] == 'typing');
    await sendTyping(alice, 'bob', true);
    final e = await got;
    expect(e['typing'], isTrue);
    expect(e['from'], 'alice');
    // Not connected: silently nothing.
    await sendTyping(alice, 'nobody', true);
  });

  test('a reject reaches the caller', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final invited = bob.callEvents.firstWhere(
      (e) => e['type'] == 'call_invite',
    );
    await alice.sendCallInvite('bob', 'call-1');
    await invited;
    final rejected = alice.callEvents.firstWhere(
      (e) => e['type'] == 'call_reject',
    );
    await bob.sendCallReject('alice');
    final event = await rejected;
    expect(event['from'], 'bob');
    expect(event['id'], 'call-1');
  });

  test('an end for an older call does not end the current one', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final events = <Map<String, dynamic>>[];
    bob.callEvents.listen(events.add);
    final invited = bob.callEvents.firstWhere(
      (e) => e['type'] == 'call_invite',
    );
    await alice.sendCallInvite('bob', 'call-2');
    await invited;
    // A "call ended" from an earlier call, delivered late.
    await alice.sendMessage(
      'call-1',
      'bob',
      '__CALL_END__',
      'call',
      extra: {'call': 'call-1'},
    );
    // A message sent after it arrives after it: by then it was ignored.
    final probe = bob.messageEvents.firstWhere((e) => e['type'] == 'probe');
    await alice.sendMessage('p1', 'bob', '', 'probe');
    await probe;
    expect(events.where((e) => e['type'] == 'call_end'), isEmpty);
    expect(bob.callIdWith('alice'), 'call-2', reason: 'still in the call');

    final ended = bob.callEvents.firstWhere((e) => e['type'] == 'call_end');
    await alice.sendCallEnd('bob', 'call-2');
    expect((await ended)['id'], 'call-2');
    expect(events.where((e) => e['type'] == 'call_end'), hasLength(1));
  });

  test('a lost peer is reported, and a call end waits for it', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final invited = bob.callEvents.firstWhere(
      (e) => e['type'] == 'call_invite',
    );
    await alice.sendCallInvite('bob', 'call-3');
    await invited;

    final lost = alice.callEvents.firstWhere(
      (e) => e['type'] == 'call_peer_lost',
    );
    final port = bob.lan.tcpPort;
    await bob.lan.stopServer();
    final event = await lost.timeout(const Duration(seconds: 10));
    expect(event, {'type': 'call_peer_lost', 'from': 'bob', 'id': 'call-3'});

    // Hanging up while bob is unreachable neither throws nor gets lost.
    await alice.sendCallEnd('bob', 'call-3');

    final ended = bob.callEvents.firstWhere((e) => e['type'] == 'call_end');
    bob.lan.tcpPort = port;
    await bob.lan.startServer();
    // Alice reconnects by herself: the pending end keeps bob wanted.
    expect((await ended.timeout(const Duration(seconds: 10)))['id'], 'call-3');
    expect(bob.callIdWith('alice'), isNull);
  });

  test('a reconnection lets the call media restore itself', () async {
    alice.listenForCallEvents();
    bob.listenForCallEvents();
    final invited = bob.callEvents.firstWhere(
      (e) => e['type'] == 'call_invite',
    );
    await alice.sendCallInvite('bob', 'call-4');
    await invited;
    final accepted = alice.callEvents.firstWhere(
      (e) => e['type'] == 'call_accept',
    );
    await bob.sendCallAccept('alice');
    await accepted;

    final port = bob.lan.tcpPort;
    await bob.lan.stopServer();
    await waitUntil(() => !alice.isConnected('bob'), 'bob gone');
    bob.lan.tcpPort = port;
    await bob.lan.startServer();
    await alice.connectToAddress('127.0.0.1', port);
    await waitUntil(
      () => aliceAudio.calls.contains('reconnected bob'),
      'media told',
    );
  });

  test('replies and actions arrive with the real sender', () async {
    final reply = bob.messageEvents.first;
    await alice.sendMessage(
      'm2',
      'bob',
      'yes',
      'message',
      extra: {'replyTo': 'm1'},
    );
    expect((await reply)['replyTo'], 'm1');

    final action = bob.messageEvents.first;
    await alice.sendAction('bob', {
      'type': 'reaction',
      'id': 'm1',
      'emoji': '👍',
      'from': 'mallory',
    });
    final got = await action;
    expect(got['type'], 'reaction');
    expect(got['emoji'], '👍');
    expect(got['from'], 'alice', reason: 'taken from the connection');
  });

  test('actions are refused for peers that are not connected', () {
    expect(
      () => alice.sendAction('carol', {'type': 'reaction'}),
      throwsStateError,
    );
  });
}
