import 'dart:async';
import 'dart:developer';

import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/shared/media/waveform.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

/// A voice note or audio file inside a bubble: play/pause, a waveform you
/// can tap or drag to seek (a slider for audio that isn't WAV), and the time.
///
/// The media player is only created on first play, so a chat full of voice
/// notes costs nothing until one is played. Until then the length and
/// waveform come from the file itself ([voiceInfoProvider]).
class AudioPlayerWidget extends ConsumerStatefulWidget {
  const AudioPlayerWidget({
    super.key,
    required this.filePath,
    required this.isMe,
    this.color,
  });

  final String filePath;
  final bool isMe;

  /// Foreground colour; defaults to the text colour of the bubble.
  final Color? color;

  @override
  ConsumerState<AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends ConsumerState<AudioPlayerWidget> {
  Player? _player;
  Future<void>? _opening;
  final List<StreamSubscription<Object?>> _subs = [];

  Duration _position = Duration.zero;
  Duration? _playerDuration;
  bool _playing = false;
  bool _failed = false;

  Future<Player?> _ensurePlayer() async {
    if (_player != null) {
      await _opening;
      return _failed ? null : _player;
    }
    final player = _player = Player();
    _subs
      ..add(
        player.stream.position.listen((pos) {
          if (mounted) setState(() => _position = pos);
        }),
      )
      ..add(
        player.stream.duration.listen((d) {
          if (mounted && d > Duration.zero) setState(() => _playerDuration = d);
        }),
      )
      ..add(
        player.stream.playing.listen((playing) {
          if (mounted) setState(() => _playing = playing);
        }),
      )
      ..add(
        player.stream.completed.listen((done) async {
          if (!done) return;
          // Back to the start, ready to play again.
          await player.pause();
          await player.seek(Duration.zero);
        }),
      );
    _opening = player.open(Media(widget.filePath), play: false).catchError((
      Object e,
    ) {
      log('Could not open ${widget.filePath}: $e');
      if (mounted) setState(() => _failed = true);
    });
    await _opening;
    return _failed ? null : player;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_player?.dispose());
    super.dispose();
  }

  Future<void> _togglePlay() async {
    final player = await _ensurePlayer();
    if (player == null) return;
    await (_playing ? player.pause() : player.play());
  }

  Future<void> _seekTo(Duration target, Duration total) async {
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > total ? total : target);
    setState(() => _position = clamped);
    final player = await _ensurePlayer();
    await player?.seek(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final chat = ChatColors.of(context);
    final fg =
        widget.color ??
        (widget.isMe ? chat.onOutgoingBubble : chat.onIncomingBubble);
    final info = ref.watch(voiceInfoProvider(widget.filePath)).value;
    final total = _playerDuration ?? info?.duration ?? Duration.zero;
    final started = _player != null && (_playing || _position > Duration.zero);
    final fraction = total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

    final Widget track;
    if (info != null) {
      track = Waveform(
        peaks: info.peaks,
        progress: fraction,
        color: fg,
        onSeek: total == Duration.zero
            ? null
            : (f) => _seekTo(total * f, total),
        semanticValue: '${_format(_position)} of ${_format(total)}',
      );
    } else {
      track = Slider(
        value: fraction,
        onChanged: total == Duration.zero
            ? null
            : (f) => _seekTo(total * f, total),
        activeColor: fg,
        inactiveColor: fg.withValues(alpha: 0.3),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.xs,
        vertical: Spacing.xs,
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: _failed ? null : _togglePlay,
            tooltip: _failed
                ? "Can't play this file"
                : (_playing ? 'Pause' : 'Play'),
            icon: Icon(
              _failed
                  ? Icons.error_outline
                  : (_playing
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_filled_rounded),
              size: 40,
              color: fg,
            ),
          ),
          Expanded(child: SizedBox(height: 36, child: track)),
          const SizedBox(width: Spacing.s),
          Text(
            // Before playing: the length. While playing: the position.
            _format(started ? _position : total),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg.withValues(alpha: 0.75),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: Spacing.s),
        ],
      ),
    );
  }
}

String _format(Duration d) {
  final m = d.inMinutes.toString().padLeft(1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Bars of a voice note; those already played are drawn solid.
///
/// Tap or drag to seek. Screen readers treat it as a slider.
class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    required this.peaks,
    required this.progress,
    required this.color,
    this.onSeek,
    this.semanticValue,
  });

  final List<double> peaks;

  /// Played fraction, `0..1`.
  final double progress;
  final Color color;

  /// Called with the fraction under the finger.
  final ValueChanged<double>? onSeek;
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    void seekAt(Offset local, double width) {
      if (width <= 0) return;
      onSeek?.call((local.dx / width).clamp(0.0, 1.0));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Semantics(
          slider: true,
          label: 'Voice note',
          value: semanticValue,
          onIncrease: onSeek == null
              ? null
              : () => onSeek!((progress + 0.1).clamp(0.0, 1.0)),
          onDecrease: onSeek == null
              ? null
              : () => onSeek!((progress - 0.1).clamp(0.0, 1.0)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: onSeek == null
                ? null
                : (d) => seekAt(d.localPosition, width),
            onHorizontalDragUpdate: onSeek == null
                ? null
                : (d) => seekAt(d.localPosition, width),
            child: CustomPaint(
              size: Size(width, constraints.maxHeight),
              painter: _WaveformPainter(
                peaks: peaks,
                progress: progress,
                played: color,
                rest: color.withValues(alpha: 0.35),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.peaks,
    required this.progress,
    required this.played,
    required this.rest,
  });

  final List<double> peaks;
  final double progress;
  final Color played;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty || size.width <= 0) return;
    final slot = size.width / peaks.length;
    final barWidth = (slot * 0.6).clamp(1.0, 4.0);
    final paint = Paint()..strokeCap = StrokeCap.round;
    final mid = size.height / 2;
    for (var i = 0; i < peaks.length; i++) {
      final x = slot * i + slot / 2;
      final h = (peaks[i] * size.height).clamp(barWidth, size.height);
      paint
        ..color = (i + 0.5) / peaks.length <= progress ? played : rest
        ..strokeWidth = barWidth;
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      old.peaks != peaks ||
      old.played != played ||
      old.rest != rest;
}
