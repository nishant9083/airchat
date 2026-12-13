import 'dart:async';

import 'package:airchat/transport/calls/call_media.dart';
import 'package:airchat/transport/calls/rtc_session.dart';
import 'package:flutter_test/flutter_test.dart';

/// An [RtcSession] that records what the call logic does with it.
class FakeSession implements RtcSession {
  FakeSession(this.name);

  final String name;
  final log = <String>[];
  final candidatesOut = StreamController<RtcCandidate>.broadcast();
  final states = StreamController<RtcLinkState>.broadcast();
  bool remoteSet = false;
  bool closed = false;
  bool muted = false;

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
  }

  setUp(() {
    wire = [];
    aliceSession = FakeSession('alice');
    bobSession = FakeSession('bob');
    alice = WebRtcCallMedia(
      send: (peer, s) async => wire.add((peer, s)),
      createSession: () async => aliceSession,
      setSpeakerphone: (_) async {},
    );
    bob = WebRtcCallMedia(
      send: (peer, s) async => wire.add((peer, s)),
      createSession: () async => bobSession,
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

  test('a failing session start ends the call cleanly', () async {
    final failing = WebRtcCallMedia(
      send: (_, _) async {},
      createSession: () async => throw StateError('no microphone'),
    );
    await expectLater(
      failing.start(start('bob', initiator: true)),
      throwsStateError,
    );
    await failing.stop();
  });

  test(
    'status: connecting, connected with quality, reconnecting, failed',
    () async {
      final media = WebRtcCallMedia(
        send: (_, _) async {},
        createSession: () async => aliceSession,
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

      aliceSession.states.add(RtcLinkState.failed);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.link, CallLink.failed);
      expect(seen.last.error, isNotNull);
    },
  );
}
