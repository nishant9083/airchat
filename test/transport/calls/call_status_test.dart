import 'package:airchat/transport/calls/call_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stats: RTT from the active candidate pair, audio packet counts', () {
    final stats = RtcStats.parse([
      {'type': 'candidate-pair', 'state': 'waiting', 'currentRoundTripTime': 9},
      {
        'type': 'candidate-pair',
        'state': 'succeeded',
        'nominated': true,
        'currentRoundTripTime': 0.035,
      },
      {
        'type': 'inbound-rtp',
        'kind': 'audio',
        'packetsLost': 3,
        'packetsReceived': 997,
      },
      {'type': 'inbound-rtp', 'kind': 'video', 'packetsLost': 500},
      {'type': 'codec', 'mimeType': 'audio/opus'},
    ]);
    expect(stats.rttMs, closeTo(35, 0.001));
    expect(stats.packetsLost, 3);
    expect(stats.packetsReceived, 997);
  });

  test('stats: remote-inbound RTT when no pair reports one', () {
    final stats = RtcStats.parse([
      {'type': 'remote-inbound-rtp', 'roundTripTime': 0.2},
    ]);
    expect(stats.rttMs, closeTo(200, 0.001));
  });

  test('quality thresholds', () {
    expect(callQualityOf(const RtcStats(rttMs: 40)), CallQuality.good);
    expect(callQualityOf(const RtcStats(rttMs: 200)), CallQuality.fair);
    expect(callQualityOf(const RtcStats(rttMs: 500)), CallQuality.poor);
    expect(
      callQualityOf(
        const RtcStats(rttMs: 20, packetsLost: 5, packetsReceived: 95),
      ),
      CallQuality.fair,
    );
  });

  test('loss is measured since the previous sample', () {
    const before = RtcStats(packetsLost: 100, packetsReceived: 900);
    const after = RtcStats(packetsLost: 100, packetsReceived: 1900);
    // 10% overall, but none lost in this interval.
    expect(callQualityOf(after, before), CallQuality.good);
  });
}
