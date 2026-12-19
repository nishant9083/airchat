import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:material_ui/material_ui.dart';

/// The line under the name: what the call is doing right now.
String callStatusLabel(CallStateProvider call) {
  final media = call.media;
  switch (call.callState) {
    case CallState.calling:
      return call.isVideo ? 'Video calling…' : 'Calling…';
    case CallState.ringing:
      return call.isVideo ? 'Incoming video call' : 'Incoming call';
    case CallState.ended:
      return call.endReason ?? 'Call ended';
    case CallState.idle:
      return '';
    case CallState.inCall:
      return switch (media?.link) {
        null || CallLink.connecting => 'Connecting…',
        CallLink.reconnecting => 'Reconnecting…',
        CallLink.failed => 'No audio',
        CallLink.connected => call.formattedCallDuration,
      };
  }
}

/// Encryption and quality of the current call, and why audio failed.
///
/// Shown once the media has started; nothing before that.
class CallMediaBadges extends StatelessWidget {
  const CallMediaBadges({
    super.key,
    required this.media,
    this.compact = false,
    this.onVideo = false,
  });

  final CallMediaStatus? media;

  /// Icons only (the floating call window, the video call header).
  final bool compact;

  /// Drawn over video: light icons whatever the theme.
  final bool onVideo;

  @override
  Widget build(BuildContext context) {
    final media = this.media;
    if (media == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final quality = media.link == CallLink.connected ? media.quality : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Spacing.s,
          runSpacing: Spacing.s,
          children: [
            _Badge(
              icon: media.encrypted ? Icons.lock_outline : Icons.lock_open,
              label: media.encrypted
                  ? 'End-to-end encrypted'
                  : 'Not encrypted: the other device needs an update',
              color: onVideo
                  ? Colors.white
                  : media.encrypted
                  ? scheme.primary
                  : scheme.error,
              compact: compact,
            ),
            if (quality != null)
              _Badge(
                icon: switch (quality) {
                  CallQuality.good => Icons.signal_cellular_alt,
                  CallQuality.fair => Icons.signal_cellular_alt_2_bar,
                  CallQuality.poor => Icons.signal_cellular_alt_1_bar,
                },
                label: switch (quality) {
                  CallQuality.good => 'Good connection',
                  CallQuality.fair => 'Fair connection',
                  CallQuality.poor => 'Poor connection',
                },
                color: onVideo
                    ? Colors.white
                    : quality == CallQuality.poor
                    ? scheme.error
                    : scheme.onSurfaceVariant,
                compact: compact,
              ),
          ],
        ),
        if (media.link == CallLink.failed && media.error != null && !compact)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.m),
            child: Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(Spacing.m),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.mic_off, color: scheme.onErrorContainer),
                    const SizedBox(width: Spacing.s),
                    Flexible(
                      child: Text(
                        media.error!,
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.label,
    required this.color,
    required this.compact,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Tooltip(
        message: label,
        child: Icon(icon, size: 16, color: color, semanticLabel: label),
      );
    }
    return Chip(
      avatar: Icon(icon, size: 18, color: color),
      label: Text(label),
      visualDensity: VisualDensity.compact,
    );
  }
}
