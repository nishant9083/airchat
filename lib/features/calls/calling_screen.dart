import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/widgets/call_media_badges.dart';
import 'package:airchat/features/calls/widgets/call_video_view.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Whether this device can switch between earpiece and loudspeaker.
bool get hasEarpiece => Platform.isAndroid || Platform.isIOS;

/// The call buttons and the duration ticker, shared by the full screen and
/// the floating window. The actions themselves are [CallControl].
mixin _CallControls<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Timer? _ticker;

  /// Rebuilds every second while connected, for the duration.
  void _tick(CallStateProvider call) {
    final connected =
        call.callState == CallState.inCall &&
        call.media?.link == CallLink.connected;
    if (connected && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!connected && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  CallControl get _actions => ref.read(callActionsProvider);

  /// The buttons for the current state: accept/decline while ringing
  /// (and "voice only" for video calls), mute/camera/speaker/hang up
  /// otherwise, nothing once ended. [speaker] also allows switching
  /// cameras: both mean a phone.
  List<Widget> _buttons(
    CallStateProvider call,
    String peerId, {
    required bool speaker,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    switch (call.callState) {
      case CallState.idle || CallState.ended:
        return const [];
      case CallState.ringing:
        return [
          CallButton(
            icon: Icons.call_end,
            label: 'Decline',
            background: scheme.error,
            foreground: scheme.onError,
            compact: compact,
            onPressed: () => _actions.reject(peerId),
          ),
          if (call.isVideo)
            CallButton(
              icon: Icons.call,
              label: 'Voice only',
              compact: compact,
              onPressed: () => _actions.accept(peerId, camera: false),
            ),
          CallButton(
            icon: call.isVideo ? Icons.videocam : Icons.call,
            label: 'Accept',
            background: scheme.primary,
            foreground: scheme.onPrimary,
            compact: compact,
            onPressed: () => _actions.accept(peerId),
          ),
        ];
      case CallState.calling || CallState.inCall:
        return [
          if (call.callState == CallState.inCall) ...[
            CallButton(
              icon: call.isMuted ? Icons.mic_off : Icons.mic,
              label: call.isMuted ? 'Unmute' : 'Mute',
              selected: call.isMuted,
              compact: compact,
              onPressed: () => _actions.setMuted(!call.isMuted),
            ),
            if (call.media?.cameraAvailable ?? false) ...[
              CallButton(
                icon: call.cameraOn ? Icons.videocam : Icons.videocam_off,
                label: call.cameraOn ? 'Turn camera off' : 'Turn camera on',
                selected: !call.cameraOn,
                compact: compact,
                onPressed: () => call.setCamera(!call.cameraOn),
              ),
              if (speaker && call.cameraOn)
                CallButton(
                  icon: Icons.cameraswitch_outlined,
                  label: 'Switch camera',
                  compact: compact,
                  onPressed: call.switchCamera,
                ),
            ],
            if (speaker)
              CallButton(
                icon: call.isSpeaker ? Icons.volume_up : Icons.phone_in_talk,
                label: call.isSpeaker ? 'Speaker on' : 'Speaker off',
                selected: call.isSpeaker,
                compact: compact,
                onPressed: () => call.setSpeaker(!call.isSpeaker),
              ),
          ],
          CallButton(
            icon: Icons.call_end,
            label: 'Hang up',
            background: scheme.error,
            foreground: scheme.onError,
            compact: compact,
            onPressed: () => _actions.hangUp(peerId),
          ),
        ];
    }
  }
}

/// The full-screen call page (phones, and desktop when expanded).
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key, required this.user, this.showSpeaker});

  final CallPeer user;

  /// Shows the loudspeaker button. Defaults to [hasEarpiece].
  final bool? showSpeaker;

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen>
    with _CallControls<CallScreen> {
  bool _leaving = false;

  void _leave() {
    if (_leaving) return;
    _leaving = true;
    Future.microtask(() {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  /// However the screen closes (Minimise, the system Back button or
  /// gesture, Esc), the call goes on in the background: the in-call banner
  /// (or the floating window) must come back, or there is no way back to
  /// the call. Only Minimise used to say so.
  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) return;
      final call = ref.read(callStateProvider);
      if (call.isCallingScreenOpen) call.setCallingScreen(false);
    },
    child: _screen(context),
  );

  Widget _screen(BuildContext context) {
    final call = ref.watch(callStateProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = widget.user.name;
    if (call.callState == CallState.idle) {
      _leave();
      return const Scaffold(body: SizedBox.shrink());
    }
    _tick(call);
    final buttons = _buttons(
      call,
      widget.user.id,
      speaker: widget.showSpeaker ?? hasEarpiece,
      compact: false,
    );
    if (call.isVideo && call.callState == CallState.inCall) {
      return _video(call, buttons);
    }
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          tooltip: 'Minimise',
          // Closing the page shows the banner (see build).
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Spacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 56,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.xl),
                Text(
                  name,
                  style: theme.textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Spacing.s),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    callStatusLabel(call),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.l),
                CallMediaBadges(media: call.media),
                const SizedBox(height: Spacing.xxxl),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: Spacing.xl,
                  runSpacing: Spacing.l,
                  children: buttons,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on _CallScreenState {
  /// The in-call video layout: the other side full screen, this device's
  /// camera in a corner, controls along the bottom. Shows the avatar while
  /// the other side's camera is off or its video hasn't arrived.
  Widget _video(CallStateProvider call, List<Widget> buttons) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = call.media;
    final streams = ref.watch(callStreamsProvider);
    final showRemote =
        (media?.remoteVideo ?? false) && (media?.remoteCamera ?? false);
    final remote = showRemote ? streams.remote() : null;
    final local = call.cameraOn ? streams.local() : null;
    final name = widget.user.name;
    // Over video, text is always light on a dark scrim.
    const onVideo = Colors.white;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (remote != null)
            CallVideoView(key: const ValueKey('remote'), stream: remote)
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 56,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: theme.textTheme.displaySmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  if (media != null && !media.remoteCamera) ...[
                    const SizedBox(height: Spacing.l),
                    Text(
                      '$name turned their camera off',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: onVideo,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          // Scrims keep text and buttons readable on any picture.
          const Align(alignment: Alignment.topCenter, child: _Scrim(top: true)),
          const Align(
            alignment: Alignment.bottomCenter,
            child: _Scrim(top: false),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    icon: const Icon(Icons.keyboard_arrow_down),
                    color: onVideo,
                    tooltip: 'Minimise',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: Spacing.s),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: onVideo,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            callStatusLabel(call),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: onVideo,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  CallMediaBadges(media: media, compact: true, onVideo: true),
                ],
              ),
            ),
          ),
          if (local != null)
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 64, right: Spacing.l),
                  child: ClipRRect(
                    borderRadius: Radii.mediumAll,
                    child: SizedBox(
                      width: 108,
                      height: 144,
                      child: CallVideoView(
                        key: const ValueKey('local'),
                        stream: local,
                        mirror: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: Spacing.xl),
                child: Theme(
                  // Button labels sit on the dark scrim.
                  data: theme.copyWith(
                    textTheme: theme.textTheme.apply(
                      bodyColor: onVideo,
                      displayColor: onVideo,
                    ),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: Spacing.l,
                    runSpacing: Spacing.l,
                    children: buttons,
                  ),
                ),
              ),
            ),
          ),
          if (media?.link == CallLink.failed && media?.error != null)
            Center(child: CallMediaBadges(media: media)),
        ],
      ),
    );
  }
}

class _Scrim extends StatelessWidget {
  const _Scrim({required this.top});

  final bool top;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      height: 160,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
          end: top ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [Colors.black.withValues(alpha: 0.6), Colors.transparent],
        ),
      ),
    ),
  );
}

/// A round call button with its label underneath.
class CallButton extends StatelessWidget {
  const CallButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.background,
    this.foreground,
    this.selected = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? background;
  final Color? foreground;

  /// Toggled on (muted, speaker on).
  final bool selected;

  /// Smaller, without the label text (the floating window).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg =
        background ??
        (selected ? scheme.inverseSurface : scheme.surfaceContainerHighest);
    final fg =
        foreground ?? (selected ? scheme.onInverseSurface : scheme.onSurface);
    final size = compact ? 48.0 : 64.0;
    final button = SizedBox.square(
      dimension: size,
      child: IconButton(
        onPressed: onPressed,
        tooltip: compact ? label : null,
        isSelected: selected,
        style: IconButton.styleFrom(backgroundColor: bg, foregroundColor: fg),
        icon: Icon(icon, size: compact ? 22 : 28, semanticLabel: label),
      ),
    );
    if (compact) return button;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(height: Spacing.s),
        ExcludeSemantics(
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
      ],
    );
  }
}

// Draggable Overlay for calling screen in desktop
class DraggableOverlayPositioned extends StatefulWidget {
  final CallPeer user;

  /// Top-left corner; null places it at the bottom right.
  final Offset? position;
  final ValueChanged<Offset> onPositionChanged;
  final VoidCallback onClose;

  const DraggableOverlayPositioned({
    super.key,
    required this.user,
    required this.position,
    required this.onPositionChanged,
    required this.onClose,
  });

  @override
  State<DraggableOverlayPositioned> createState() =>
      _DraggableOverlayPositionedState();
}

class _DraggableOverlayPositionedState
    extends State<DraggableOverlayPositioned> {
  Offset? _position;
  Offset? _dragStart;
  Offset? _startPosition;

  // Overlay size constants (should match DraggableOverlayWidget)
  static const double overlayWidth = 320;
  static const double overlayHeight = 200;

  @override
  void initState() {
    super.initState();
    _position = widget.position;
  }

  void _onPanStart(DragStartDetails details) {
    _dragStart = details.globalPosition;
    _startPosition = _clamped(MediaQuery.sizeOf(context));
  }

  /// Where to draw it: the chosen position, or bottom right, kept on
  /// screen when the window is smaller than where it was left.
  Offset _clamped(Size screen) {
    final maxX = (screen.width - overlayWidth).clamp(0.0, double.infinity);
    final maxY = (screen.height - overlayHeight).clamp(0.0, double.infinity);
    final p = _position ?? Offset(maxX - 24, maxY - 24);
    return Offset(p.dx.clamp(0.0, maxX), p.dy.clamp(0.0, maxY));
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_dragStart == null || _startPosition == null) return;
    final delta = details.globalPosition - _dragStart!;

    // Get screen size
    final Size screenSize = MediaQuery.of(context).size;

    // Calculate new position
    double newDx = _startPosition!.dx + delta.dx;
    double newDy = _startPosition!.dy + delta.dy;

    // Clamp to screen bounds
    newDx = newDx.clamp(0.0, screenSize.width - overlayWidth);
    newDy = newDy.clamp(0.0, screenSize.height - overlayHeight);

    setState(() {
      _position = Offset(newDx, newDy);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    final p = _position;
    if (p != null) widget.onPositionChanged(p);
    _dragStart = null;
    _startPosition = null;
  }

  @override
  void didUpdateWidget(covariant DraggableOverlayPositioned oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.position != oldWidget.position) {
      _position = widget.position;
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = _clamped(MediaQuery.sizeOf(context));
    return Positioned(
      left: at.dx,
      top: at.dy,
      child: GestureDetector(
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        child: DraggableOverlayWidget(
          user: widget.user,
          onClose: widget.onClose,
        ),
      ),
    );
  }
}

/// The floating call window on desktop.
class DraggableOverlayWidget extends ConsumerStatefulWidget {
  const DraggableOverlayWidget({
    super.key,
    required this.onClose,
    required this.user,
  });

  final CallPeer user;
  final VoidCallback onClose;

  @override
  ConsumerState<DraggableOverlayWidget> createState() =>
      _DraggableOverlayWidgetState();
}

class _DraggableOverlayWidgetState extends ConsumerState<DraggableOverlayWidget>
    with _CallControls<DraggableOverlayWidget> {
  @override
  Widget build(BuildContext context) {
    final call = ref.watch(callStateProvider);
    if (call.currentCallUserId == null) return const SizedBox.shrink();
    _tick(call);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final user = widget.user;
    return Material(
      elevation: 8,
      color: scheme.surfaceContainerHigh,
      borderRadius: Radii.largeAll,
      child: SizedBox(
        width: _DraggableOverlayPositionedState.overlayWidth,
        height: _DraggableOverlayPositionedState.overlayHeight,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.m),
          child: Column(
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.move,
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: scheme.primaryContainer,
                      child: Text(
                        user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: Spacing.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name,
                            style: theme.textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            callStatusLabel(call),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    CallMediaBadges(media: call.media, compact: true),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Hide',
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
              if (call.media?.link == CallLink.failed &&
                  call.media?.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.s),
                  child: Text(
                    call.media!.error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: Spacing.l,
                children: _buttons(
                  call,
                  user.id,
                  speaker: false,
                  compact: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
