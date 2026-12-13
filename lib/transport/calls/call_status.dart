/// Whether a call's media path is up.
enum CallLink {
  /// Starting, or negotiating with the other device.
  connecting,
  connected,

  /// Was connected, lost the path; WebRTC is trying to recover.
  reconnecting,

  /// Could not start or could not recover.
  failed,
}

/// How well the call is going, from round-trip time and packet loss.
enum CallQuality { good, fair, poor }

/// What the call screen shows about the media of the current call.
class CallMediaStatus {
  const CallMediaStatus({
    required this.link,
    required this.encrypted,
    this.quality,
    this.error,
  });

  /// Before anything is known: connecting, encryption as announced.
  const CallMediaStatus.connecting({required this.encrypted})
    : link = CallLink.connecting,
      quality = null,
      error = null;

  final CallLink link;

  /// WebRTC (DTLS-SRTP) rather than 1.0/1.1 raw audio.
  final bool encrypted;

  /// Null until measured (and always for 1.0/1.1 audio).
  final CallQuality? quality;

  /// Why the media failed, for the user.
  final String? error;

  CallMediaStatus copyWith({
    CallLink? link,
    CallQuality? quality,
    String? error,
  }) => CallMediaStatus(
    link: link ?? this.link,
    encrypted: encrypted,
    quality: quality ?? this.quality,
    error: error ?? this.error,
  );

  @override
  bool operator ==(Object other) =>
      other is CallMediaStatus &&
      other.link == link &&
      other.encrypted == encrypted &&
      other.quality == quality &&
      other.error == error;

  @override
  int get hashCode => Object.hash(link, encrypted, quality, error);

  @override
  String toString() =>
      'CallMediaStatus($link, encrypted: $encrypted, $quality, $error)';
}

/// Round-trip time and packet counters from one WebRTC stats report.
class RtcStats {
  const RtcStats({this.rttMs, this.packetsLost = 0, this.packetsReceived = 0});

  final double? rttMs;
  final int packetsLost;
  final int packetsReceived;

  /// Reads the selected candidate pair's RTT and the inbound audio
  /// counters out of `getStats()` reports (`type` plus values).
  factory RtcStats.parse(Iterable<Map<dynamic, dynamic>> reports) {
    double? rtt;
    var lost = 0;
    var received = 0;
    for (final r in reports) {
      switch (r['type']) {
        case 'candidate-pair':
          final active = r['nominated'] == true || r['state'] == 'succeeded';
          final value = r['currentRoundTripTime'];
          if (active && value is num) rtt = value * 1000;
        case 'remote-inbound-rtp':
          final value = r['roundTripTime'];
          if (rtt == null && value is num) rtt = value * 1000;
        case 'inbound-rtp':
          if (r['kind'] != null && r['kind'] != 'audio') continue;
          final l = r['packetsLost'];
          final p = r['packetsReceived'];
          if (l is num) lost += l.toInt();
          if (p is num) received += p.toInt();
      }
    }
    return RtcStats(rttMs: rtt, packetsLost: lost, packetsReceived: received);
  }
}

/// Quality over the interval between two samples: loss is the share of
/// packets lost since [previous] (all packets if there is none).
CallQuality callQualityOf(RtcStats now, [RtcStats? previous]) {
  final lost = now.packetsLost - (previous?.packetsLost ?? 0);
  final received = now.packetsReceived - (previous?.packetsReceived ?? 0);
  final total = lost + received;
  final lossPercent = total <= 0 ? 0.0 : lost * 100 / total;
  final rtt = now.rttMs ?? 0;
  if (rtt > 400 || lossPercent > 8) return CallQuality.poor;
  if (rtt > 150 || lossPercent > 2) return CallQuality.fair;
  return CallQuality.good;
}
