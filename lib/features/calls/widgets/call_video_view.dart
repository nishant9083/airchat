import 'package:airchat/transport/connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

/// Where the call screen gets the video streams of the current call.
/// Overridden in widget tests, which have no native video.
class CallStreams {
  const CallStreams({required this.local, required this.remote});

  final MediaStream? Function() local;
  final MediaStream? Function() remote;
}

final callStreamsProvider = Provider<CallStreams>((ref) {
  final connection = ref.watch(connectionServiceProvider);
  return CallStreams(
    local: () => connection.callLocalStream,
    remote: () => connection.callRemoteStream,
  );
});

/// Shows one video stream. Owns the native renderer for as long as it is
/// on screen.
class CallVideoView extends StatefulWidget {
  const CallVideoView({
    super.key,
    required this.stream,
    this.mirror = false,
    this.cover = true,
  });

  final MediaStream stream;

  /// Mirrors the picture: used for the self view, like a mirror.
  final bool mirror;

  /// Fills the area (cropping) rather than fitting inside it.
  final bool cover;

  @override
  State<CallVideoView> createState() => _CallVideoViewState();
}

class _CallVideoViewState extends State<CallVideoView> {
  final _renderer = RTCVideoRenderer();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _renderer.initialize();
    if (!mounted) return;
    _renderer.srcObject = widget.stream;
    setState(() => _ready = true);
  }

  @override
  void didUpdateWidget(CallVideoView old) {
    super.didUpdateWidget(old);
    if (_ready && old.stream != widget.stream) {
      _renderer.srcObject = widget.stream;
    }
  }

  @override
  void dispose() {
    _renderer
      ..srcObject = null
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.expand();
    return RTCVideoView(
      _renderer,
      mirror: widget.mirror,
      objectFit: widget.cover
          ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
          : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
    );
  }
}
