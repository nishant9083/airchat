import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

/// A photo or video taken with [CameraPage].
typedef CameraShot = ({String path, bool video});

/// Opens the camera full screen: tap the shutter for a photo, hold it to
/// record a video (let go to stop). Completes with what was taken, or null
/// if closed. Phones only.
Future<CameraShot?> openCamera(BuildContext context) =>
    Navigator.of(context).push<CameraShot>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const CameraPage(),
      ),
    );

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

enum _Status { starting, ready, denied, failed }

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  var _status = _Status.starting;
  var _index = 0;
  var _flash = FlashMode.off;
  var _busy = false;

  // Recording: when it started, and a ticker for the time shown.
  DateTime? _recordingSince;
  Timer? _ticker;

  bool get _recording => _recordingSince != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    final c = _controller;
    _controller = null;
    if (c != null) unawaited(_disposeQuietly(c));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The camera is released while the app is in the background and opened
    // again on return (also after granting access in Settings).
    if (state == AppLifecycleState.inactive) {
      _stopTicker();
      unawaited(_release());
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
        // The back camera first.
        final back = _cameras.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
        );
        _index = back < 0 ? 0 : back;
      }
      if (_cameras.isEmpty) {
        if (mounted) setState(() => _status = _Status.failed);
        return;
      }
      await _open(_cameras[_index]);
    } on CameraException catch (e) {
      log('Camera: ${e.code} ${e.description}');
      if (mounted) setState(() => _status = _statusFor(e));
    }
  }

  _Status _statusFor(CameraException e) =>
      e.code.contains('AccessDenied') || e.code.contains('Restricted')
      ? _Status.denied
      : _Status.failed;

  /// Lets go of the camera. On Android one camera session is shared by every
  /// controller, so the old one must be gone before another is opened, or
  /// closing it later takes the new one down too.
  Future<void> _release() async {
    final c = _controller;
    if (c == null) return;
    if (mounted) {
      setState(() => _controller = null);
    } else {
      _controller = null;
    }
    await _disposeQuietly(c);
  }

  static Future<void> _disposeQuietly(CameraController c) async {
    try {
      await c.dispose();
    } catch (e) {
      // A camera that never started fully can't be released cleanly.
      log('Camera release: $e');
    }
  }

  Future<void> _open(CameraDescription camera) async {
    await _release();
    Future<CameraController> make({required bool audio}) async {
      final c = CameraController(
        camera,
        ResolutionPreset.veryHigh,
        enableAudio: audio,
      );
      await c.initialize();
      return c;
    }

    CameraController controller;
    try {
      controller = await make(audio: true);
    } on CameraException catch (e) {
      // No microphone access: photos, and videos without sound.
      if (!e.code.startsWith('Audio')) rethrow;
      controller = await make(audio: false);
    }
    await _applyFlash(controller);
    if (!mounted) {
      await _disposeQuietly(controller);
      return;
    }
    setState(() {
      _controller = controller;
      _status = _Status.ready;
    });
  }

  Future<void> _applyFlash(CameraController c) async {
    try {
      await c.setFlashMode(_flash);
    } catch (_) {
      // Front cameras often have no flash.
    }
  }

  /// Front to back and back: the same controller moves to the other camera
  /// (it closes the old one first). If that fails, start over on it.
  Future<void> _flip() async {
    if (_cameras.length < 2 || _busy || _recording) return;
    final next = (_index + 1) % _cameras.length;
    _busy = true;
    try {
      final c = _controller;
      try {
        if (c == null) throw CameraException('NoController', null);
        await c.setDescription(_cameras[next]);
        await _applyFlash(c);
        _index = next;
        if (mounted) setState(() => _status = _Status.ready);
      } catch (e) {
        log('Camera switch: $e');
        _index = next;
        await _open(_cameras[next]);
      }
    } on CameraException catch (e) {
      log('Camera: ${e.code} ${e.description}');
      if (mounted) setState(() => _status = _statusFor(e));
    } catch (e) {
      log('Camera: $e');
      if (mounted) setState(() => _status = _Status.failed);
    } finally {
      _busy = false;
    }
  }

  Future<void> _cycleFlash() async {
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    try {
      await _controller?.setFlashMode(next);
      setState(() => _flash = next);
    } on CameraException {
      // No flash on this camera.
    }
  }

  Future<void> _takePhoto() async {
    final c = _controller;
    if (c == null || _busy || _recording || c.value.isTakingPicture) return;
    _busy = true;
    try {
      unawaited(HapticFeedback.lightImpact());
      final file = await c.takePicture();
      if (mounted) {
        Navigator.pop<CameraShot>(context, (path: file.path, video: false));
      }
    } on CameraException catch (e) {
      log('Photo: ${e.code} ${e.description}');
      _snack("Couldn't take the photo");
    } finally {
      _busy = false;
    }
  }

  Future<void> _startRecording() async {
    final c = _controller;
    if (c == null || _busy || _recording) return;
    _busy = true;
    try {
      // Hold the flash on while recording, as a torch.
      if (_flash == FlashMode.always) {
        await c.setFlashMode(FlashMode.torch);
      }
      await c.startVideoRecording();
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _recordingSince = DateTime.now());
      _ticker = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => setState(() {}),
      );
    } on CameraException catch (e) {
      log('Video: ${e.code} ${e.description}');
      _snack("Couldn't start recording");
    } finally {
      _busy = false;
    }
  }

  Future<void> _stopRecording() async {
    final c = _controller;
    final since = _recordingSince;
    if (c == null || since == null) return;
    _stopTicker();
    try {
      final file = await c.stopVideoRecording();
      if (_flash == FlashMode.always) await c.setFlashMode(_flash);
      // Let go at once: too short for a video, so take a photo instead.
      if (DateTime.now().difference(since) <
          const Duration(milliseconds: 600)) {
        unawaited(File(file.path).delete().catchError((_) => File(file.path)));
        await _takePhoto();
        return;
      }
      if (mounted) {
        Navigator.pop<CameraShot>(context, (path: file.path, video: true));
      }
    } on CameraException catch (e) {
      log('Video stop: ${e.code} ${e.description}');
      _snack("Couldn't save the video");
    }
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (mounted) setState(() => _recordingSince = null);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: switch (_status) {
                  _Status.ready when controller != null => Center(
                    child: ClipRRect(
                      borderRadius: Radii.largeAll,
                      child: AspectRatio(
                        // The preview's ratio is landscape; the phone is
                        // held upright.
                        aspectRatio: 1 / controller.value.aspectRatio,
                        child: CameraPreview(controller),
                      ),
                    ),
                  ),
                  _Status.denied => _Message(
                    text:
                        'AirChat needs camera access to take photos and '
                        'videos.',
                    action: 'Open settings',
                    onAction: () => unawaited(openAppSettings()),
                  ),
                  _Status.failed => _Message(
                    text: "The camera couldn't be opened.",
                    action: 'Try again',
                    onAction: () {
                      setState(() => _status = _Status.starting);
                      unawaited(_start());
                    },
                  ),
                  _ => const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                },
              ),
              _bottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final since = _recordingSince;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close',
            color: Colors.white,
            icon: const Icon(Icons.close_rounded),
            onPressed: _recording ? null : () => Navigator.pop(context),
          ),
          const Spacer(),
          if (since != null)
            DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.red.shade700,
                borderRadius: BorderRadius.circular(Radii.full),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.m,
                  vertical: Spacing.xs,
                ),
                child: Text(
                  formatDuration(DateTime.now().difference(since)),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          const Spacer(),
          IconButton(
            tooltip: switch (_flash) {
              FlashMode.auto => 'Flash: auto',
              FlashMode.always => 'Flash: on',
              _ => 'Flash: off',
            },
            color: Colors.white,
            icon: Icon(switch (_flash) {
              FlashMode.auto => Icons.flash_auto_rounded,
              FlashMode.always => Icons.flash_on_rounded,
              _ => Icons.flash_off_rounded,
            }),
            onPressed: _status == _Status.ready && !_recording
                ? _cycleFlash
                : null,
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final ready = _status == _Status.ready;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.xl,
        Spacing.l,
        Spacing.xl,
        Spacing.xl,
      ),
      child: Column(
        children: [
          AnimatedOpacity(
            duration: Durations.short4,
            opacity: _recording ? 0 : 1,
            child: const Text(
              'Tap for a photo, hold for a video',
              style: TextStyle(color: Colors.white70),
            ),
          ),
          const SizedBox(height: Spacing.l),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox.square(dimension: 48),
              _Shutter(
                enabled: ready,
                recording: _recording,
                onTap: _takePhoto,
                onHoldStart: _startRecording,
                onHoldEnd: _stopRecording,
              ),
              IconButton(
                tooltip: 'Switch camera',
                color: Colors.white,
                iconSize: 28,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white12,
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.flip_camera_ios_rounded),
                onPressed: ready && _cameras.length > 1 && !_recording
                    ? _flip
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The round shutter: a white ring and disc; red and larger while
/// recording.
class _Shutter extends StatelessWidget {
  const _Shutter({
    required this.enabled,
    required this.recording,
    required this.onTap,
    required this.onHoldStart,
    required this.onHoldEnd,
  });

  final bool enabled;
  final bool recording;
  final VoidCallback onTap;
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: 'Shutter',
    hint: 'Tap for a photo, hold for a video',
    child: GestureDetector(
      onTap: enabled ? onTap : null,
      onLongPressStart: enabled ? (_) => onHoldStart() : null,
      onLongPressEnd: enabled ? (_) => onHoldEnd() : null,
      onLongPressCancel: enabled ? onHoldEnd : null,
      child: AnimatedContainer(
        duration: Durations.short4,
        curve: Easing.standard,
        width: recording ? 96 : 80,
        height: recording ? 96 : 80,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
        padding: const EdgeInsets.all(5),
        child: AnimatedContainer(
          duration: Durations.short4,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: recording
                ? Colors.red.shade600
                : Colors.white.withValues(alpha: enabled ? 1 : 0.4),
          ),
        ),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.no_photography_outlined,
            color: Colors.white70,
            size: 48,
          ),
          const SizedBox(height: Spacing.l),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          if (action != null) ...[
            const SizedBox(height: Spacing.l),
            FilledButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    ),
  );
}
