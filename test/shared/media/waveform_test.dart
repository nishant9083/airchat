import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:airchat/shared/media/waveform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A 16-bit PCM WAV with the given samples (one channel unless [channels]).
Uint8List wav(
  List<int> samples, {
  int sampleRate = 8000,
  int channels = 1,
  int? dataLength,
}) {
  final data = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(i * 2, samples[i], Endian.little);
  }
  final h = ByteData(44);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      h.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  h.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  h
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * channels * 2, Endian.little)
    ..setUint16(32, channels * 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tag(36, 'data');
  h.setUint32(40, dataLength ?? samples.length * 2, Endian.little);
  return Uint8List.fromList([
    ...h.buffer.asUint8List(),
    ...data.buffer.asUint8List(),
  ]);
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('waveform'));
  tearDown(() => tmp.delete(recursive: true));

  String write(String name, List<int> bytes) {
    final f = File(p.join(tmp.path, name))..writeAsBytesSync(bytes);
    return f.path;
  }

  test('duration and loud/quiet halves', () {
    // One second at 8 kHz: quiet first half, loud second half.
    final samples = [
      for (var i = 0; i < 8000; i++)
        ((i < 4000 ? 1000 : 30000) * math.sin(i / 5)).round(),
    ];
    final info = voiceInfoFromFile(write('a.wav', wav(samples)), bars: 10)!;
    expect(info.duration, const Duration(seconds: 1));
    expect(info.peaks, hasLength(10));
    expect(info.peaks.reduce(math.max), 1.0);
    for (var i = 0; i < 5; i++) {
      expect(info.peaks[i], lessThan(0.1), reason: 'bar $i');
    }
    for (var i = 5; i < 10; i++) {
      expect(info.peaks[i], greaterThan(0.9), reason: 'bar $i');
    }
  });

  test('a header still saying 0 bytes uses the file size', () {
    final path = write('b.wav', wav(List.filled(16000, 500), dataLength: 0));
    final info = voiceInfoFromFile(path, bars: 4)!;
    expect(info.duration, const Duration(seconds: 2));
  });

  test('stereo uses the louder channel', () {
    final samples = [for (var i = 0; i < 800; i++) i.isEven ? 0 : 20000];
    final info = voiceInfoFromFile(
      write('c.wav', wav(samples, channels: 2)),
      bars: 4,
    )!;
    expect(info.duration, const Duration(milliseconds: 50));
    expect(info.peaks, everyElement(1.0));
  });

  test('silence still draws a low bar', () {
    final info = voiceInfoFromFile(
      write('d.wav', wav(List.filled(800, 0))),
      bars: 8,
    )!;
    expect(info.peaks, everyElement(0.05));
  });

  test('anything that is not 16-bit PCM WAV gives null', () {
    expect(voiceInfoFromFile(write('e.m4a', [0, 1, 2, 3, 4, 5])), isNull);
    expect(voiceInfoFromFile(p.join(tmp.path, 'missing.wav')), isNull);
    final eightBit = wav(List.filled(10, 0));
    ByteData.sublistView(eightBit).setUint16(34, 8, Endian.little);
    expect(voiceInfoFromFile(write('f.wav', eightBit)), isNull);
  });

  test('readVoiceInfo runs in another isolate', () async {
    final info = await readVoiceInfo(write('g.wav', wav(List.filled(80, 9))));
    expect(info!.peaks, hasLength(40));
  });
}
