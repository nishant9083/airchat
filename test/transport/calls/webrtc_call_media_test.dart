import 'dart:async';

import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/calls/rtc_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

/// Stands in for a native media stream; only its identity matters here.
class FakeStream implements MediaStream {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An [RtcSession] that records what the call logic does with it.
class FakeSession implements RtcSession {
  FakeSession(this.name);

  final String name;
  final log = <String>[];
  final candidatesOut = StreamController<RtcCandidate>.broadcast();
  final states = StreamController<RtcLinkState>.broadcast();
  final remoteOut = StreamController<MediaStream>.broadcast();
  bool remoteSet = false;
  bool closed = false;
  bool muted = false;

  /// Set by the factory: whether a camera was asked for and "opened".
  bool camera = false;
  bool cameraEnabled = true;
  int switches = 0;

  @override
  bool get hasCamera => camera;

  @override
  MediaStream? get localStream => camera ? FakeStream() : null;

  @override
  Stream<MediaStream> get remoteStreams => remoteOut.stream;

  @override
  Future<void> setCameraEnabled(bool on) async => cameraEnabled = on;

  @override
  Future<void> switchCamera() async => switches++;

  @override
  Stream<RtcCandidate> get candidates => candidatesOut.stream;
  @override
  Stream<RtcLinkState> get linkState => states.stream;

  @override
  Future<String> createOffer() async {
    log.add('offer');
    return 'sdp-offer-$name';
  }

  @override
  Future<String> answer(String offerSdp) async {
    log.add('answer to $offerSdp');
    remoteSet = true;
    return 'sdp-answer-$name';
  }

  @override
  Future<void> acceptAnswer(String answerSdp) async {
    log.add('accept $answerSdp');
    remoteSet = true;
  }

  int restarts = 0;

  @override
  Future<String> restartOffer() async {
    restarts++;
    log.add('restart offer $restarts');
    return 'sdp-restart-$name-$restarts';
  }

  @override
  Future<void> addCandidate(RtcCandidate c) async {
    // A real peer connection rejects candidates before the remote SDP.
    if (!remoteSet) throw StateError('candidate before remote description');
    log.add('ice ${c.candidate}');
  }

  @override
  Future<void> setMuted(bool m) async => muted = m;

  /// Returned by [stats]; tests change it between polls.
  RtcStats nextStats = const RtcStats(rttMs: 20);

  @override
  Future<RtcStats> stats() async => nextStats;

  @override
  Future<void> close() async {
    closed = true;
    await candidatesOut.close();
    await states.close();
    await remoteOut.close();
  }
}

void main() {
  late FakeSession aliceSession;
  late FakeSession bobSession;
  late WebRtcCallMedia alice;
  late WebRtcCallMedia bob;
  late List<(String, Map<String, dynamic>)> wire;

  /// Delivers what each side sent to the other, like the transport does
  /// (adding `from`).
  Future<void> deliver() async {
    while (wire.isNotEmpty) {
      final (to, signal) = wire.removeAt(0);
      final from = to == 'bob' ? 'alice' : 'bob';
      await (to == 'bob' ? bob : alice).onSignal(from, {
        ...signal,
        'from': from,
      });
    }
    // Let status events (delivered asynchronously) reach listeners.
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() {
    wire = [];
    aliceSession = FakeSession('alice');
    bobSession = FakeSession('bob');
    alice = WebRtcCallMedia(
      send: (peer, s) async => wire.add((peer, s)),
      createSession: ({required video, required camera}) async =>
          aliceSession..camera = camera,
      setSpeakerphone: (_) async {},
    );
    bob = WebRtcCallMedia(
      send: (peer, s) async => wire.add((peer, s)),
      createSession: ({required video, required camera}) async =>
          bobSession..camera = camera,
      setSpeakerphone: (_) async {},
    );
  });

  tearDown(() async {
    await alice.dispose();
    await bob.dispose();
  });

  CallMediaStart start(String peer, {required bool initiator}) =>
      CallMediaStart(
        peerId: peer,
        peerIp: '10.0.0.2',
        callId: 'c1',
        initiator: initiator,
      );

  test('the caller offers, the callee answers, candidates follow', () async {
    await bob.start(start('alice', initiator: false));
    await alice.start(start('bob', initiator: true));
    expect(wire.single.$2, {
      'type': 'call_signal',
      'call': 'c1',
      'kind': 'offer',
      'sdp': 'sdp-offer-alice',
    });
    await deliver();
    expect(bobSession.log, ['answer to sdp-offer-alice']);
    expect(aliceSession.log, ['offer', 'accept sdp-answer-bob']);

    aliceSession.candidatesOut.add(const RtcCandidate('cand-a', '0', 0));
    bobSession.candidatesOut.add(const RtcCandidate('cand-b', '0', 0));
    await Future<void>.delayed(Duration.zero);
    await deliver();
    expect(bobSession.log.last, 'ice cand-a');
    expect(aliceSession.log.last, 'ice cand-b');
  });

  test('an offer that overtakes the local start is replayed', () async {
    await alice.start(start('bob', initiator: true));
    // Bob hasn't started yet when the offer arrives.
    await deliver();
    expect(bobSession.log, isEmpty);
    await bob.start(start('alice', initiator: false));
    expect(bobSession.log, ['answer to sdp-offer-alice']);
    expect(wire.single.$2['kind'], 'answer');
  });

  test('candidates before the remote description wait for it', () async {
    await bob.start(start('alice', initiator: false));
    await bob.onSignal('alice', {
      'type': 'call_signal',
      'call': 'c1',
      'kind': 'ice',
      'candidate': 'early',
      'sdpMid': '0',
      'sdpMLineIndex': 0,
    });
    expect(bobSession.log, isEmpty);
    await bob.onSignal('alice', {
      'call': 'c1',
      'kind': 'offer',
      'sdp': 'sdp-offer-alice',
    });
    expect(bobSession.log, ['answer to sdp-offer-alice', 'ice early']);
  });

  test(
    'signals from another peer, another call or malformed are ignored',
    () async {
      await bob.start(start('alice', initiator: false));
      await bob.onSignal('mallory', {
        'call': 'c1',
        'kind': 'offer',
        'sdp': 'evil',
      });
      await bob.onSignal('alice', {
        'call': 'other',
        'kind': 'offer',
        'sdp': 'x',
      });
      await bob.onSignal('alice', {'call': 'c1', 'kind': 'offer', 'sdp': 42});
      await bob.onSignal('alice', {
        'call': 'c1',
        'kind': 'ice',
        'candidate': '',
      });
      await bob.onSignal('alice', {'kind': 'offer', 'sdp': 'no call id'});
      expect(bobSession.log, isEmpty);
      expect(wire, isEmpty);

      // A second offer for the same call is not answered twice.
      await bob.onSignal('alice', {'call': 'c1', 'kind': 'offer', 'sdp': 'o1'});
      await bob.onSignal('alice', {'call': 'c1', 'kind': 'offer', 'sdp': 'o2'});
      expect(bobSession.log, ['answer to o1']);
    },
  );

  test(
    'mute reaches the session; stop closes it and forgets the call',
    () async {
      await alice.start(start('bob', initiator: true));
      await alice.setMuted(true);
      expect(aliceSession.muted, isTrue);
      await alice.stop();
      expect(aliceSession.closed, isTrue);
      wire.clear();
      // Late answer for the ended call: buffered as "early", not applied.
      await alice.onSignal('bob', {'call': 'c1', 'kind': 'answer', 'sdp': 'a'});
      expect(aliceSession.log, ['offer']);
    },
  );

  test('early signals are bounded', () async {
    for (var i = 0; i < 500; i++) {
      await bob.onSignal('alice', {
        'call': 'c1',
        'kind': 'ice',
        'candidate': 'c$i',
      });
    }
    // Remote description first, then at most the buffered candidates.
    await alice.start(start('bob', initiator: true));
    await deliver();
    await bob.start(start('alice', initiator: false));
    // The offer survived the flood and was answered first.
    expect(bobSession.log.first, 'answer to sdp-offer-alice');
    final ice = bobSession.log.where((l) => l.startsWith('ice')).length;
    expect(ice, WebRtcCallMedia.maxEarlySignals);
  });

  CallMediaStart video(
    String peer, {
    required bool initiator,
    bool camera = true,
  }) => CallMediaStart(
    peerId: peer,
    peerIp: '10.0.0.2',
    callId: 'c1',
    initiator: initiator,
    video: true,
    camera: camera,
  );

  group('video', () {
    test('both cameras on: video status, loudspeaker, remote stream', () async {
      final speaker = <bool>[];
      final media = WebRtcCallMedia(
        send: (peer, s) async => wire.add((peer, s)),
        createSession: ({required video, required camera}) async =>
            aliceSession..camera = camera,
        setSpeakerphone: (on) async => speaker.add(on),
      );
      addTearDown(media.dispose);
      final seen = <CallMediaStatus>[];
      final sub = media.status.listen(seen.add);
      addTearDown(sub.cancel);

      await media.start(video('bob', initiator: true));
      expect(aliceSession.camera, isTrue);
      expect(speaker, [true]);
      expect(seen.last.video, isTrue);
      expect(seen.last.localCamera, isTrue);
      expect(seen.last.cameraAvailable, isTrue);
      expect(seen.last.remoteCamera, isTrue);
      expect(seen.last.remoteVideo, isFalse);
      expect(media.localStream, isNotNull);
      // With a camera there is nothing to announce, only the offer.
      expect(wire.map((w) => w.$2['kind']), ['offer']);

      final stream = FakeStream();
      aliceSession.remoteOut.add(stream);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.remoteVideo, isTrue);
      expect(media.remoteStream, same(stream));

      await media.stop();
      expect(media.remoteStream, isNull);
    });

    test('answering without the camera tells the caller', () async {
      final seen = <CallMediaStatus>[];
      final sub = alice.status.listen(seen.add);
      addTearDown(sub.cancel);
      await alice.start(video('bob', initiator: true));
      await bob.start(video('alice', initiator: false, camera: false));
      expect(bobSession.camera, isFalse);
      expect(bob.localStream, isNull);
      await deliver();
      expect(seen.last.remoteCamera, isFalse);
      expect(seen.last.localCamera, isTrue);
    });

    test('turning the camera off and on reaches the other side', () async {
      final seen = <CallMediaStatus>[];
      final sub = bob.status.listen(seen.add);
      addTearDown(sub.cancel);
      await alice.start(video('bob', initiator: true));
      await bob.start(video('alice', initiator: false));
      await deliver();

      await alice.setCamera(false);
      expect(aliceSession.cameraEnabled, isFalse);
      await deliver();
      expect(seen.last.remoteCamera, isFalse);

      await alice.setCamera(true);
      await deliver();
      expect(aliceSession.cameraEnabled, isTrue);
      expect(seen.last.remoteCamera, isTrue);

      await alice.switchCamera();
      expect(aliceSession.switches, 1);
    });

    test(
      'camera signals are ignored in voice calls and when malformed',
      () async {
        final seen = <CallMediaStatus>[];
        final sub = bob.status.listen(seen.add);
        addTearDown(sub.cancel);
        await bob.start(start('alice', initiator: false));
        await bob.onSignal('alice', {
          'type': 'call_signal',
          'call': 'c1',
          'kind': 'camera',
          'on': false,
        });
        expect(seen.every((s) => !s.video && !s.remoteCamera), isTrue);
        await bob.stop();

        await bob.start(video('alice', initiator: false));
        await bob.onSignal('alice', {
          'type': 'call_signal',
          'call': 'c1',
          'kind': 'camera',
          'on': 'no',
        });
        expect(seen.last.remoteCamera, isTrue);
      },
    );

    test('no camera in a voice call: setCamera does nothing', () async {
      await alice.start(start('bob', initiator: true));
      wire.clear();
      await alice.setCamera(true);
      expect(wire, isEmpty);
      expect(aliceSession.camera, isFalse);
    });
  });

  test('a failing session start ends the call cleanly', () async {
    final failing = WebRtcCallMedia(
      send: (_, _) async {},
      createSession: ({required video, required camera}) async =>
          throw StateError('no microphone'),
    );
    await expectLater(
      failing.start(start('bob', initiator: true)),
      throwsStateError,
    );
    await failing.stop();
  });

  test(
    'status: connecting, connected with quality, then reconnecting',
    () async {
      final media = WebRtcCallMedia(
        send: (_, _) async {},
        createSession: ({required video, required camera}) async =>
            aliceSession..camera = camera,
        setSpeakerphone: (_) async {},
        statsInterval: const Duration(milliseconds: 10),
      );
      addTearDown(media.dispose);
      final seen = <CallMediaStatus>[];
      final sub = media.status.listen(seen.add);
      addTearDown(sub.cancel);

      await media.start(start('bob', initiator: true));
      expect(seen.single, const CallMediaStatus.connecting(encrypted: true));

      aliceSession.states.add(RtcLinkState.connected);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(seen.last.link, CallLink.connected);
      expect(seen.last.quality, CallQuality.good);

      // Heavy loss since the last sample turns it poor.
      aliceSession.nextStats = const RtcStats(
        rttMs: 20,
        packetsLost: 50,
        packetsReceived: 100,
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      // Reported for the interval with the loss; later intervals without
      // new loss are good again.
      expect(seen.map((s) => s.quality), contains(CallQuality.poor));

      aliceSession.states.add(RtcLinkState.disconnected);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.link, CallLink.reconnecting);

      // Once connected, even a failed path is "reconnecting": the call
      // keeps trying until the call layer gives up.
      aliceSession.states.add(RtcLinkState.failed);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.link, CallLink.reconnecting);
      expect(seen.last.error, isNull);
    },
  );

  test('a call that never connected is shown as failed', () async {
    final seen = <CallMediaStatus>[];
    final sub = alice.status.listen(seen.add);
    addTearDown(sub.cancel);
    await alice.start(start('bob', initiator: true));
    wire.clear();
    aliceSession.states.add(RtcLinkState.failed);
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.link, CallLink.failed);
    expect(seen.last.error, isNotNull);
    expect(aliceSession.restarts, 0, reason: 'nothing to restore');
  });

  group('recovery', () {
    /// A call between alice (caller) and bob, connected on both sides.
    Future<void> connected() async {
      await bob.start(start('alice', initiator: false));
      await alice.start(start('bob', initiator: true));
      await deliver();
      aliceSession.states.add(RtcLinkState.connected);
      bobSession.states.add(RtcLinkState.connected);
      await Future<void>.delayed(Duration.zero);
    }

    test('the caller restarts a lost call; the callee answers it', () async {
      await connected();
      aliceSession.states.add(RtcLinkState.failed);
      await Future<void>.delayed(Duration.zero);
      expect(wire.single.$2, {
        'type': 'call_signal',
        'call': 'c1',
        'kind': 'offer',
        'sdp': 'sdp-restart-alice-1',
        'restart': true,
      });
      await deliver();
      expect(bobSession.log.last, 'answer to sdp-restart-alice-1');
      expect(aliceSession.log.last, 'accept sdp-answer-bob');

      final seen = <CallMediaStatus>[];
      final sub = alice.status.listen(seen.add);
      addTearDown(sub.cancel);
      aliceSession.states.add(RtcLinkState.connected);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.link, CallLink.connected);
    });

    test('the callee asks the caller to restart', () async {
      await connected();
      bobSession.states.add(RtcLinkState.failed);
      await Future<void>.delayed(Duration.zero);
      expect(wire.single.$2['kind'], 'restart');
      await deliver();
      expect(aliceSession.restarts, 1, reason: 'asked, so it restarts');
      expect(bobSession.log.last, 'answer to sdp-restart-alice-1');
    });

    test('while the other device is unreachable, it waits for it', () async {
      final session = FakeSession('carol');
      var reachable = true;
      final caller = WebRtcCallMedia(
        send: (peer, s) async {
          if (!reachable) throw StateError('Not connected to $peer');
          wire.add((peer, s));
        },
        createSession: ({required video, required camera}) async => session,
        setSpeakerphone: (_) async {},
        restartInterval: const Duration(hours: 1),
      );
      addTearDown(caller.dispose);
      await caller.start(start('bob', initiator: true));
      wire.clear();
      session.states.add(RtcLinkState.connected);
      await Future<void>.delayed(Duration.zero);

      reachable = false;
      session.states.add(RtcLinkState.failed);
      await Future<void>.delayed(Duration.zero);
      expect(wire, isEmpty, reason: 'the attempt failed quietly');

      reachable = true;
      await caller.onPeerReconnected('someone else');
      expect(wire, isEmpty);
      await caller.onPeerReconnected('bob');
      expect(wire.single.$2['restart'], true);
    });

    test('a plain second offer is still ignored', () async {
      await connected();
      final before = List.of(bobSession.log);
      await bob.onSignal('alice', {
        'type': 'call_signal',
        'call': 'c1',
        'kind': 'offer',
        'sdp': 'again',
      });
      expect(bobSession.log, before);
      expect(wire, isEmpty);
    });

    test(
      'a restart from the side that did not place the call is ignored',
      () async {
        await connected();
        await alice.onSignal('bob', {
          'type': 'call_signal',
          'call': 'c1',
          'kind': 'offer',
          'sdp': 'from-callee',
          'restart': true,
        });
        expect(aliceSession.log, isNot(contains('answer to from-callee')));
        expect(wire, isEmpty);
      },
    );
  });
}
