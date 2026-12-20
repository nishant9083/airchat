import 'dart:async';
import 'dart:io';

import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

/// What a voice note is recorded with: the `record` plugin in the app, a
/// fake in tests.
abstract class VoiceRecorderBackend {
  /// Throws if the microphone may not be used.
  Future<void> ensurePermission();
  Future<void> start(String path);

  /// Completes with the file written, or null.
  Future<String?> stop();
  Future<void> pause();
  Future<void> resume();
  Future<void> dispose();
}

/// The `record` plugin, made on first use: making one talks to the
/// platform, which every open chat would otherwise do just by showing the
/// mic button.
class RecordBackend implements VoiceRecorderBackend {
  AudioRecorder? _recorder;
  AudioRecorder get _audio => _recorder ??= AudioRecorder();

  /// Only the microphone permission is needed: recordings go to the app's
  /// own media folder, which needs no storage permission. (v1.0 also asked
  /// for `Permission.storage`, which Android 13+ always denies, so recording
  /// failed on newer phones.)
  @override
  Future<void> ensurePermission() async {
    await _audio.hasPermission();
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      throw Exception('Microphone permission is required to record audio');
    }
  }

  @override
  Future<void> start(String path) => _audio.start(
    const RecordConfig(
      encoder: AudioEncoder.wav,
      bitRate: 128000,
      sampleRate: 44100,
      noiseSuppress: true,
      echoCancel: true,
    ),
    path: path,
  );

  @override
  Future<String?> stop() => _audio.stop();

  @override
  Future<void> pause() => _audio.pause();

  @override
  Future<void> resume() => _audio.resume();

  @override
  Future<void> dispose() async => _recorder?.dispose();
}

/// Where voice notes are recorded: AirChat Voice Notes/Sent.
Future<String> voiceNotesFolder() async =>
    p.join(await getAirChatFilesDir(), MediaFolder.voiceNotes.path(sent: true));

/// Makes the composer's recorder; tests swap in one with a fake backend.
VoiceRecorder Function() newVoiceRecorder = VoiceRecorder.new;

/// A voice note being recorded in the composer: start, pause and resume,
/// then send or discard. Listeners hear of every change, and of the time
/// shown going up a second.
class VoiceRecorder extends ChangeNotifier {
  VoiceRecorder({
    VoiceRecorderBackend? backend,
    Future<String> Function()? folder,
    DateTime Function()? now,
  }) : _backend = backend ?? RecordBackend(),
       _folder = folder ?? voiceNotesFolder,
       _now = now ?? DateTime.now;

  final VoiceRecorderBackend _backend;
  final Future<String> Function() _folder;
  final DateTime Function() _now;

  final _stopwatch = Stopwatch();
  Timer? _ticker;
  String? _path;
  bool _recording = false;
  bool _busy = false;

  /// Recording, paused or not.
  bool get isRecording => _recording;
  bool get isPaused => _recording && !_stopwatch.isRunning;

  /// How long has been recorded, pauses left out.
  Duration get elapsed => _stopwatch.elapsed;

  /// Starts recording. Throws if it can't (no microphone, no permission).
  Future<void> start() async {
    if (_recording || _busy) return;
    _busy = true;
    try {
      await _backend.ensurePermission();
      final folder = Directory(await _folder());
      await folder.create(recursive: true);
      // Named so the other device files it with voice notes too.
      final path = p.join(folder.path, voiceNoteFileName(_now()));
      await _backend.start(path);
      _path = path;
      _recording = true;
      _stopwatch
        ..reset()
        ..start();
      var shown = 0;
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        final seconds = elapsed.inSeconds;
        if (seconds != shown) {
          shown = seconds;
          notifyListeners();
        }
      });
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  Future<void> pause() async {
    if (!_recording || isPaused) return;
    await _backend.pause();
    _stopwatch.stop();
    notifyListeners();
  }

  Future<void> resume() async {
    if (!isPaused) return;
    await _backend.resume();
    _stopwatch.start();
    notifyListeners();
  }

  /// Stops and completes with the recording's path, or null if nothing was
  /// recorded.
  Future<String?> finish() async {
    if (!_recording) return null;
    final path = _path;
    final written = await _end();
    return written == null ? null : path;
  }

  /// Stops and deletes the recording.
  Future<void> discard() async {
    if (!_recording) return;
    final path = _path;
    try {
      await _end();
    } finally {
      if (path != null) {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      }
    }
  }

  Future<String?> _end() async {
    _ticker?.cancel();
    _stopwatch.stop();
    _recording = false;
    _path = null;
    notifyListeners();
    return _backend.stop();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    // Leaving the chat while recording throws the recording away.
    final path = _recording ? _path : null;
    _recording = false;
    unawaited(_close(path));
    super.dispose();
  }

  Future<void> _close(String? discardPath) async {
    try {
      if (discardPath != null) {
        await _backend.stop();
        final file = File(discardPath);
        if (file.existsSync()) await file.delete();
      }
    } catch (e) {
      debugPrint('Voice note: $e');
    } finally {
      await _backend.dispose();
    }
  }
}
