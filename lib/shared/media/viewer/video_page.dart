import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:airchat/shared/media/video_thumbnails.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

/// Makes the player a video page uses; overridden in tests, which have no
/// native media library.
final viewerPlayerFactoryProvider = Provider<Player Function()>(
  (ref) => Player.new,
);

/// A video in the viewer.
///
/// Its still shows at once (the same image the bubble showed, so the
/// opening animation lands on it). A player is made only while this is the
/// page on screen ([active]), plays straight away, and pauses when you
/// swipe on; the player goes away with the page.
///
/// The controls are our own, not media_kit's: theirs claim every
/// horizontal and vertical drag over the whole video (even with their
/// swipe gestures off), so the viewer could neither page nor close from a
/// video. Ours take no drags: tap shows or hides them (with the viewer's
/// bar, [showControls]/[onTap]), double-tap a side skips 10 s, holding
/// plays at 2x, and only the seek slider takes a sideways drag.
class VideoPage extends ConsumerStatefulWidget {
  const VideoPage({
    super.key,
    required this.path,
    required this.active,
    this.showControls = true,
    this.onTap,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final String path;
  final bool active;
  final bool showControls;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onDragUpdate;
  final ValueChanged<Velocity>? onDragEnd;

  @override
  ConsumerState<VideoPage> createState() => VideoPageState();
}

class VideoPageState extends ConsumerState<VideoPage> {
  static const _skip = Duration(seconds: 10);

  Player? _player;
  VideoController? _controller;
  final List<StreamSubscription<Object?>> _subs = [];

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _muted = false;

  /// While the slider is held: where it is, not where the player is.
  double? _scrubbing;

  /// "+10 s" or "−10 s" for a moment after a double-tap, and which side.
  String? _flash;
  bool _flashRight = false;
  Timer? _flashTimer;
  double _doubleTapX = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(VideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _player == null ? _start() : unawaited(_player!.play());
    } else if (!widget.active && oldWidget.active) {
      unawaited(_player?.pause());
      if (_fullscreen) unawaited(_setFullscreen(false));
    }
  }

  /// The player couldn't be made or the file couldn't be opened.
  bool _failed = false;

  bool _fullscreen = false;

  /// Phones: landscape (for a landscape video) without the system bars.
  /// Desktop: the window goes full screen.
  Future<void> _setFullscreen(bool on) async {
    if (mounted) setState(() => _fullscreen = on);
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        final state = _player?.state;
        final landscape =
            (state?.width ?? 0) >= (state?.height ?? 0) && state?.width != null;
        await SystemChrome.setPreferredOrientations(
          on && landscape
              ? const [
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ]
              : const [],
        );
        await SystemChrome.setEnabledSystemUIMode(
          on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      } else {
        await windowManager.setFullScreen(on);
      }
    } catch (e) {
      log('Full screen unavailable: $e');
    }
  }

  void _start() {
    final Player player;
    try {
      player = ref.read(viewerPlayerFactoryProvider)();
      _controller = VideoController(player);
    } catch (e) {
      log('Video player unavailable: $e');
      _failed = true;
      return;
    }
    _player = player;
    _subs
      ..add(
        player.stream.position.listen((p) {
          if (mounted) setState(() => _position = p);
        }),
      )
      ..add(
        player.stream.duration.listen((d) {
          if (mounted) setState(() => _duration = d);
        }),
      )
      ..add(
        player.stream.playing.listen((p) {
          if (mounted) setState(() => _playing = p);
        }),
      )
      ..add(
        player.stream.completed.listen((done) async {
          if (!done) return;
          // Back to the start, paused, controls up: ready to replay.
          await player.pause();
          await player.seek(Duration.zero);
        }),
      );
    unawaited(
      player.open(Media(widget.path)).catchError((Object e) {
        log("Couldn't open ${widget.path}: $e");
        if (mounted) setState(() => _failed = true);
      }),
    );
  }

  @override
  void dispose() {
    // Never leave the app rotated or without its bars.
    if (_fullscreen) unawaited(_setFullscreen(false));
    _flashTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_player?.dispose());
    super.dispose();
  }

  /// Play or pause; the viewer calls this for Space.
  void togglePlay() {
    final player = _player;
    if (player == null) return;
    unawaited(_playing ? player.pause() : player.play());
  }

  void _seek(Duration to) {
    final clamped = to < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && to > _duration ? _duration : to);
    setState(() => _position = clamped);
    unawaited(_player?.seek(clamped));
  }

  void _onDoubleTap() {
    if (_player == null) return;
    final width = context.size?.width ?? 0;
    final forward = _doubleTapX > width / 2;
    _seek(forward ? _position + _skip : _position - _skip);
    _flashTimer?.cancel();
    setState(() {
      _flash = forward ? '+10 s' : '−10 s';
      _flashRight = forward;
    });
    _flashTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final thumb = ref.watch(videoThumbProvider(widget.path)).value;
    final controller = _controller;
    final player = _player;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _doubleTapX = d.localPosition.dx,
      onDoubleTap: _onDoubleTap,
      onLongPressStart: player == null
          ? null
          : (_) => unawaited(player.setRate(2)),
      onLongPressEnd: player == null
          ? null
          : (_) => unawaited(player.setRate(1)),
      // Vertical drags close the viewer. Nothing here takes horizontal
      // ones, so they page.
      onVerticalDragUpdate: widget.onDragUpdate == null
          ? null
          : (d) => widget.onDragUpdate!(d.delta),
      onVerticalDragEnd: widget.onDragEnd == null
          ? null
          : (d) => widget.onDragEnd!(d.velocity),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (thumb != null)
            Image.file(thumb.image, fit: BoxFit.contain, gaplessPlayback: true),
          if (controller != null)
            Video(
              controller: controller,
              // Until the first frame, the still underneath shows.
              fill: Colors.transparent,
              // No media_kit controls (`NoVideoControls` is just null).
              controls: null,
            ),
          if (_failed)
            const Center(child: _Pill(text: "Can't play this video")),
          if (_flash != null)
            Align(
              alignment: _flashRight
                  ? const Alignment(0.6, 0)
                  : const Alignment(-0.6, 0),
              child: _Pill(text: _flash!),
            ),
          IgnorePointer(
            ignoring: !widget.showControls,
            child: AnimatedOpacity(
              opacity: widget.showControls ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: IconButton(
                      tooltip: _playing ? 'Pause' : 'Play',
                      iconSize: 64,
                      color: Colors.white,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black38,
                      ),
                      onPressed: player == null ? null : togglePlay,
                      icon: Icon(
                        _playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _BottomBar(
                      position: _scrubbing == null
                          ? _position
                          : _duration * _scrubbing!,
                      duration: _duration,
                      muted: _muted,
                      fullscreen: _fullscreen,
                      onFullscreen: player == null
                          ? null
                          : () => unawaited(_setFullscreen(!_fullscreen)),
                      onScrubStart: (v) => setState(() => _scrubbing = v),
                      onScrub: (v) => setState(() => _scrubbing = v),
                      onScrubEnd: (v) {
                        setState(() => _scrubbing = null);
                        _seek(_duration * v);
                      },
                      onMute: player == null
                          ? null
                          : () {
                              setState(() => _muted = !_muted);
                              unawaited(player.setVolume(_muted ? 0 : 100));
                            },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.position,
    required this.duration,
    required this.muted,
    required this.fullscreen,
    required this.onFullscreen,
    required this.onScrubStart,
    required this.onScrub,
    required this.onScrubEnd,
    required this.onMute,
  });

  final Duration position;
  final Duration duration;
  final bool muted;
  final bool fullscreen;
  final VoidCallback? onFullscreen;
  final ValueChanged<double> onScrubStart;
  final ValueChanged<double> onScrub;
  final ValueChanged<double> onScrubEnd;
  final VoidCallback? onMute;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: Colors.white,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final total = duration.inMilliseconds;
    final value = total == 0
        ? 0.0
        : (position.inMilliseconds / total).clamp(0.0, 1.0);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0x99000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 4, 8),
          child: Row(
            children: [
              Text(formatDuration(position), style: style),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.white30,
                    thumbColor: Colors.white,
                    overlayColor: Colors.white24,
                  ),
                  child: Slider(
                    value: value,
                    onChangeStart: total == 0 ? null : onScrubStart,
                    onChanged: total == 0 ? null : onScrub,
                    onChangeEnd: total == 0 ? null : onScrubEnd,
                    semanticFormatterCallback: (_) =>
                        '${formatDuration(position)} of '
                        '${formatDuration(duration)}',
                  ),
                ),
              ),
              Text(formatDuration(duration), style: style),
              IconButton(
                tooltip: muted ? 'Unmute' : 'Mute',
                color: Colors.white,
                onPressed: onMute,
                icon: Icon(
                  muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                ),
              ),
              IconButton(
                tooltip: fullscreen ? 'Exit full screen' : 'Full screen',
                color: Colors.white,
                onPressed: onFullscreen,
                icon: Icon(
                  fullscreen
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
    ),
  );
}
