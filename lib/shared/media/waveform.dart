import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the player shows before it has loaded the file: the length and
/// the peaks of a voice note, one value in `0..1` per bar.
class VoiceInfo {
  const VoiceInfo({required this.duration, required this.peaks});

  final Duration duration;
  final List<double> peaks;
}

/// Reads [VoiceInfo] from a voice note.
///
/// Voice notes are recorded as 16-bit PCM WAV, so the waveform is read from
/// the file itself on both devices: nothing extra travels over the network
/// and notes from older versions get a waveform too. Other formats (an
/// `.m4a` shared as a file, say) return `null` and the player falls back to
/// a plain slider.
Future<VoiceInfo?> readVoiceInfo(String path, {int bars = 40}) =>
    Isolate.run(() => voiceInfoFromFile(path, bars: bars));

/// Synchronous worker for [readVoiceInfo]; public for tests.
VoiceInfo? voiceInfoFromFile(String path, {int bars = 40}) {
  final file = File(path);
  if (!file.existsSync()) return null;
  final raf = file.openSync();
  try {
    final header = raf.readSync(math.min(raf.lengthSync(), 4096));
    final format = parseWavHeader(header);
    if (format == null) return null;
    final (:dataOffset, :dataLength, :channels, :sampleRate) = format;
    final frameBytes = 2 * channels;
    // While recording, or if the recorder never fixed the header, the
    // length field can be 0 or too large: trust the file size instead.
    final onDisk = raf.lengthSync() - dataOffset;
    final available = dataLength == 0 ? onDisk : math.min(dataLength, onDisk);
    final frames = available ~/ frameBytes;
    final duration = Duration(microseconds: frames * 1000000 ~/ sampleRate);
    if (frames <= 0) {
      return VoiceInfo(
        duration: duration,
        peaks: normalizePeaks(List.filled(bars, 0)),
      );
    }

    final peaks = List<double>.filled(bars, 0);
    final framesPerBar = frames / bars;
    // Read in 64 KiB blocks so memory stays flat for long notes.
    const block = 64 * 1024;
    raf.setPositionSync(dataOffset);
    var frame = 0;
    while (frame < frames) {
      final want = math.min(block ~/ frameBytes, frames - frame) * frameBytes;
      final bytes = raf.readSync(want);
      if (bytes.isEmpty) break;
      final data = ByteData.sublistView(bytes);
      for (var o = 0; o + frameBytes <= bytes.length; o += frameBytes) {
        var amp = 0;
        for (var c = 0; c < channels; c++) {
          amp = math.max(amp, data.getInt16(o + 2 * c, Endian.little).abs());
        }
        final bar = math.min(bars - 1, (frame / framesPerBar).floor());
        final v = amp / 32768;
        if (v > peaks[bar]) peaks[bar] = v;
        frame++;
      }
    }
    return VoiceInfo(duration: duration, peaks: normalizePeaks(peaks));
  } on FileSystemException {
    return null;
  } finally {
    raf.closeSync();
  }
}

/// Finds the PCM data in a WAV header, or null if it isn't 16-bit PCM.
({int dataOffset, int dataLength, int channels, int sampleRate})?
parseWavHeader(Uint8List bytes) {
  if (bytes.length < 12) return null;
  final d = ByteData.sublistView(bytes);
  String tag(int at) => String.fromCharCodes(bytes.sublist(at, at + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  var at = 12;
  int? channels;
  int? sampleRate;
  while (at + 8 <= bytes.length) {
    final id = tag(at);
    final size = d.getUint32(at + 4, Endian.little);
    final body = at + 8;
    if (id == 'fmt ') {
      if (body + 16 > bytes.length) return null;
      final format = d.getUint16(body, Endian.little);
      final bits = d.getUint16(body + 14, Endian.little);
      // 1 = PCM, 0xFFFE = extensible (still PCM for 16-bit recordings).
      if ((format != 1 && format != 0xFFFE) || bits != 16) return null;
      channels = d.getUint16(body + 2, Endian.little);
      sampleRate = d.getUint32(body + 4, Endian.little);
      if (channels == 0 || sampleRate == 0) return null;
    } else if (id == 'data') {
      if (channels == null || sampleRate == null) return null;
      return (
        dataOffset: body,
        dataLength: size,
        channels: channels,
        sampleRate: sampleRate,
      );
    }
    at = body + size + (size.isOdd ? 1 : 0);
  }
  return null;
}

/// Scales peaks so the loudest bar is 1, with a small floor so silence still
/// draws a visible bar.
List<double> normalizePeaks(List<double> peaks) {
  final top = peaks.fold<double>(0, math.max);
  if (top <= 0) return List.filled(peaks.length, 0.05);
  return [for (final v in peaks) math.max(0.05, v / top)];
}

/// Length and waveform of the voice note at a path, or null for audio that
/// isn't 16-bit WAV; cached while any bubble shows it.
final voiceInfoProvider = FutureProvider.autoDispose.family<VoiceInfo?, String>(
  (ref, path) => readVoiceInfo(path),
);
