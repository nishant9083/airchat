import 'dart:async';

import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/shared/media/voice_playback.dart';
import 'package:airchat/shared/media/waveform.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A voice note or audio file inside a bubble: play/pause, a waveform you
/// can tap or drag to seek (a slider for audio that isn't WAV), and the time.
///
/// Playback belongs to the chat ([voicePlaybackProvider] for [peerId]), not
/// to this widget, so it keeps going when the bubble scrolls out of view and
/// only one note plays at a time. Until a note is played its length and
/// waveform come from the file itself ([voiceInfoProvider]).
class AudioPlayerWidget extends ConsumerWidget {
  const AudioPlayerWidget({
    super.key,
    required this.peerId,
    required this.filePath,
    required this.isMe,
    this.color,
  });

  /// The chat the note belongs to; its player plays it.
  final String peerId;
  final String filePath;
  final bool isMe;

  /// Foreground colour; defaults to the text colour of the bubble.
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = voicePlaybackProvider(peerId);
    // Only the bubble of the loaded note rebuilds as it plays.
    final live = ref.watch(
      provider.select((s) => s.path == filePath ? s : null),
    );
    final failed = ref.watch(
      provider.select((s) => s.failed.contains(filePath)),
    );
    final playback = ref.read(provider.notifier);
    final playing = live?.playing ?? false;
    final position = live?.position ?? Duration.zero;

    final chat = ChatColors.of(context);
    final fg = color ?? (isMe ? chat.onOutgoingBubble : chat.onIncomingBubble);
    final info = ref.watch(voiceInfoProvider(filePath)).value;
    final total = live?.duration ?? info?.duration ?? Duration.zero;
    final started = live != null && (playing || position > Duration.zero);
    final fraction = total.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

    void seekTo(Duration target) {
      final clamped = target < Duration.zero
          ? Duration.zero
          : (target > total ? total : target);
      unawaited(playback.seek(filePath, clamped));
    }

    final Widget track;
    if (info != null) {
      track = Waveform(
        peaks: info.peaks,
        progress: fraction,
        color: fg,
        onSeek: total == Duration.zero ? null : (f) => seekTo(total * f),
        semanticValue: '${_format(position)} of ${_format(total)}',
      );
    } else {
      track = Slider(
        value: fraction,
        onChanged: total == Duration.zero ? null : (f) => seekTo(total * f),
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
            onPressed: failed
                ? null
                : () => unawaited(playback.toggle(filePath)),
            tooltip: failed
                ? "Can't play this file"
                : (playing ? 'Pause' : 'Play'),
            icon: Icon(
              failed
                  ? Icons.error_outline
                  : (playing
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
            _format(started ? position : total),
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
