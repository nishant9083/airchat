import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/features/chat/widgets/composer_button.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

class AudioRecorderWidget extends StatefulWidget {
  final void Function(String filePath, String fileName) onRecordingComplete;

  /// Whether recording is allowed. Voice notes can be recorded offline; they
  /// wait in the outbox like any message.
  final bool enabled;

  const AudioRecorderWidget({
    super.key,
    required this.onRecordingComplete,
    this.enabled = true,
  });

  @override
  State<AudioRecorderWidget> createState() => _AudioRecorderWidgetState();
}

class _AudioRecorderWidgetState extends State<AudioRecorderWidget>
    with TickerProviderStateMixin {
  /// Created on first use: making one talks to the platform plugin, which
  /// every open chat would otherwise do just by showing the button.
  AudioRecorder? _recorder;
  AudioRecorder get _audioRecorder => _recorder ??= AudioRecorder();
  bool _isRecording = false;
  bool _isPaused = false;
  Duration _recordingDuration = Duration.zero;
  Timer? _timer;
  String? _recordingPath;
  late ValueNotifier<bool> _recNotifier;
  late ValueNotifier<bool> _pauseNotifier;
  late ValueNotifier<Duration> _durationNotifier;

  @override
  void initState() {
    super.initState();
    _recNotifier = ValueNotifier(_isRecording);
    _pauseNotifier = ValueNotifier(_isPaused);
    _durationNotifier = ValueNotifier(_recordingDuration);
  }

  @override
  void dispose() {
    unawaited(_recorder?.dispose());
    _timer?.cancel();
    _recNotifier.dispose();
    _pauseNotifier.dispose();
    _durationNotifier.dispose();
    super.dispose();
  }

  /// Only the microphone permission is needed: recordings go to the app's
  /// own media folder, which needs no storage permission. (v1.0 also asked
  /// for `Permission.storage`, which Android 13+ always denies, so recording
  /// failed on newer phones.)
  Future<void> _requestPermissions() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      throw Exception('Microphone permission is required to record audio');
    }
  }

  Future<void> _startRecording() async {
    if (!widget.enabled) return;

    try {
      await _audioRecorder.hasPermission();
      await _requestPermissions();

      final directory = Directory(
        p.join(
          await getAirChatFilesDir(),
          MediaFolder.voiceNotes.path(sent: true),
        ),
      );
      await directory.create(recursive: true);
      // Named so the other device files it with voice notes too.
      final fileName = voiceNoteFileName(DateTime.now());
      _recordingPath = p.join(directory.path, fileName);

      await _audioRecorder.start(
        RecordConfig(
          encoder: AudioEncoder.wav,
          bitRate: 128000,
          sampleRate: 44100,
          noiseSuppress: true,
          echoCancel: true,
        ),
        path: _recordingPath!,
      );

      _isRecording = true;
      _isPaused = false;
      _recordingDuration = Duration.zero;
      _recNotifier.value = _isRecording;
      _pauseNotifier.value = _isPaused;
      _durationNotifier.value = _recordingDuration;

      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) async {
        if (_isRecording && !_isPaused) {
          _recordingDuration += const Duration(seconds: 1);
          _durationNotifier.value = _recordingDuration;
        }
      });
    } catch (e) {
      debugPrint('Error starting recording: $e');
      _showErrorSnackBar('Failed to start recording');
    }
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;

    try {
      final path = await _audioRecorder.stop();
      _timer?.cancel();

      _isRecording = false;
      _isPaused = false;
      _recNotifier.value = _isRecording;
      _pauseNotifier.value = _isPaused;

      if (path != null && _recordingPath != null) {
        final fileName = _recordingPath!.split(Platform.pathSeparator).last;
        widget.onRecordingComplete(_recordingPath!, fileName);
      }
    } catch (e) {
      debugPrint('Error stopping recording: $e');
      _showErrorSnackBar('Failed to stop recording');
    }
  }

  Future<void> _pauseRecording() async {
    if (!_isRecording || _isPaused) return;

    try {
      await _audioRecorder.pause();
      _isPaused = true;
      _pauseNotifier.value = _isPaused;
    } catch (e) {
      debugPrint('Error pausing recording: $e');
    }
  }

  Future<void> _resumeRecording() async {
    if (!_isRecording || !_isPaused) return;

    try {
      await _audioRecorder.resume();
      _isPaused = false;
      _pauseNotifier.value = _isPaused;
    } catch (e) {
      debugPrint('Error resuming recording: $e');
    }
  }

  Future<void> _cancelRecording() async {
    if (!_isRecording) return;

    try {
      await _audioRecorder.stop();
      _timer?.cancel();

      _isRecording = false;
      _isPaused = false;
      _recordingDuration = Duration.zero;
      _recNotifier.value = _isRecording;
      _pauseNotifier.value = _isPaused;
      _durationNotifier.value = _recordingDuration;

      // Delete the recording file
      if (_recordingPath != null && File(_recordingPath!).existsSync()) {
        await File(_recordingPath!).delete();
      }
    } catch (e) {
      debugPrint('Error canceling recording: $e');
    }
  }

  void _showErrorSnackBar(String message) {
    if (mounted) SnackbarUtil.show(context, message: message);
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  void _showRecordingBottomSheet() {
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.xl,
              Spacing.s,
              Spacing.xl,
              Spacing.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.mic, color: scheme.error, size: 40),
                const SizedBox(height: Spacing.m),
                ValueListenableBuilder<Duration>(
                  valueListenable: _durationNotifier,
                  builder: (context, value, _) => Text(
                    _formatDuration(value),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.l),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton.outlined(
                      tooltip: 'Discard',
                      iconSize: 28,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await _cancelRecording();
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    ),
                    const SizedBox(width: Spacing.xl),
                    ValueListenableBuilder<bool>(
                      valueListenable: _pauseNotifier,
                      builder: (context, isPaused, _) => IconButton.filledTonal(
                        tooltip: isPaused ? 'Resume' : 'Pause',
                        iconSize: 28,
                        icon: Icon(isPaused ? Icons.mic : Icons.pause),
                        onPressed: isPaused
                            ? _resumeRecording
                            : _pauseRecording,
                      ),
                    ),
                    const SizedBox(width: Spacing.xl),
                    IconButton.filled(
                      tooltip: 'Send',
                      iconSize: 28,
                      icon: const Icon(Icons.send_rounded),
                      onPressed: () async {
                        await _stopRecording();
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      // If the sheet goes away another way, drop the recording.
      if (_isRecording) _cancelRecording();
    });
  }

  Future<void> _record() async {
    await _startRecording();
    if (mounted && _isRecording) _showRecordingBottomSheet();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _recNotifier,
      builder: (context, isRecording, _) => ComposerButton(
        tooltip: 'Record a voice note',
        icon: Icons.mic_rounded,
        onPressed: widget.enabled && !isRecording ? _record : null,
      ),
    );
  }
}
