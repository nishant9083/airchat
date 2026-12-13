import 'dart:async';

import 'package:airchat/shared/format/time_format.dart';

/// Speed and time left of one running transfer.
class TransferRate {
  const TransferRate({required this.bytesPerSecond, required this.remaining});

  /// Smoothed throughput.
  final double bytesPerSecond;

  /// Estimated time to finish, or null while there isn't enough data.
  final Duration? remaining;
}

/// Turns the transport's progress events into speed and time-left figures.
///
/// Progress arrives as a fraction of the file, a few times a second. The
/// meter keeps the last sample per transfer and an exponential moving
/// average of the byte rate, so the numbers don't jump with every event.
/// Nothing is stored: it's display-only and starts over after a restart.
class TransferMeter {
  TransferMeter({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, _Sample> _samples = {};
  final Map<String, TransferRate> _rates = {};
  final _changes = StreamController<String>.broadcast();

  /// Weight of the newest sample in the moving average.
  static const smoothing = 0.3;

  /// How long a transfer must run before a time left is shown.
  static const warmUp = Duration(seconds: 1);

  /// Ids whose rate changed.
  Stream<String> get changes => _changes.stream;

  TransferRate? rateOf(String id) => _rates[id];

  /// Records [progress] (0..1) of a [totalBytes] transfer.
  void update(String id, double progress, int totalBytes) {
    final now = _clock();
    final bytes = (progress.clamp(0, 1) * totalBytes).round();
    final last = _samples[id];
    if (last == null || bytes < last.bytes) {
      // First sample, or the transfer restarted from an earlier offset.
      _samples[id] = _Sample(now, bytes, now, null);
      return;
    }
    final dt = now.difference(last.at).inMicroseconds / 1e6;
    if (dt <= 0) return;
    final instant = (bytes - last.bytes) / dt;
    final rate = last.rate == null
        ? instant
        : smoothing * instant + (1 - smoothing) * last.rate!;
    _samples[id] = _Sample(now, bytes, last.started, rate);

    Duration? remaining;
    if (rate > 0 && now.difference(last.started) >= warmUp) {
      remaining = Duration(
        milliseconds: ((totalBytes - bytes) / rate * 1000).round(),
      );
    }
    _rates[id] = TransferRate(bytesPerSecond: rate, remaining: remaining);
    _changes.add(id);
  }

  /// Forgets a transfer that finished, failed, paused or was cancelled.
  void end(String id) {
    _samples.remove(id);
    if (_rates.remove(id) != null) _changes.add(id);
  }

  Future<void> dispose() => _changes.close();
}

class _Sample {
  _Sample(this.at, this.bytes, this.started, this.rate);

  final DateTime at;
  final int bytes;
  final DateTime started;
  final double? rate;
}

/// "1.2 MB/s · 12 s left", or just the speed while the estimate warms up.
String describeRate(TransferRate rate) {
  final speed = '${formatBytes(rate.bytesPerSecond.round())}/s';
  final left = rate.remaining;
  if (left == null) return speed;
  return '$speed · ${_formatLeft(left)} left';
}

String _formatLeft(Duration d) {
  if (d.inHours >= 1) return '${d.inHours} h ${d.inMinutes.remainder(60)} min';
  if (d.inMinutes >= 1) return '${d.inMinutes} min';
  return '${d.inSeconds < 1 ? 1 : d.inSeconds} s';
}
