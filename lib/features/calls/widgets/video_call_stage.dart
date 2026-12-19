import 'dart:async';

import 'package:airchat/app/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Builds one side's picture; [cover] fills the area (cropping) instead of
/// fitting inside it.
typedef StageView = Widget Function(bool cover);

/// The corners the self-view tile snaps to.
enum TileCorner { topLeft, topRight, bottomLeft, bottomRight }

/// The video of a call, like WhatsApp: one side full screen, the other in a
/// small tile.
///
/// - **Tap the tile** to swap which side is big.
/// - **Drag the tile** anywhere; it snaps to the nearest corner (a flick
///   throws it).
/// - **Tap the big picture** for [onTap] (the call screen shows or hides
///   its controls); **double-tap** it to switch between filling the screen
///   and showing the whole picture.
///
/// Both views keep their keys while they swap places, so the native video
/// renderers aren't recreated. With [pip] only the big picture is shown
/// (picture-in-picture is too small for a tile).
class VideoCallStage extends StatefulWidget {
  const VideoCallStage({
    super.key,
    required this.remote,
    this.local,
    this.onTap,
    this.insets = const EdgeInsets.all(Spacing.l),
    this.pip = false,
  });

  /// The other side: its video, or its avatar while there is none.
  final StageView remote;

  /// This device's camera; null while it is off (no tile then).
  final StageView? local;

  final VoidCallback? onTap;

  /// Where the tile may go: kept clear of the call screen's bars.
  final EdgeInsets insets;

  final bool pip;

  /// The tile's size (portrait, like a phone camera).
  static const tileSize = Size(108, 152);

  @override
  State<VideoCallStage> createState() => VideoCallStageState();
}

@visibleForTesting
class VideoCallStageState extends State<VideoCallStage> {
  bool _swapped = false;
  bool _cover = true;
  TileCorner _corner = TileCorner.topRight;

  /// The tile's top-left while it is being dragged.
  Offset? _drag;

  /// Whether this device's camera is the big picture.
  bool get swapped => _swapped;

  TileCorner get corner => _corner;

  /// Whether the big picture fills the screen (cropping) or fits inside.
  bool get cover => _cover;

  @override
  void didUpdateWidget(VideoCallStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The camera went off while it was the big picture: back to the other
    // side, or nothing would show.
    if (widget.local == null && _swapped) _swapped = false;
  }

  void _swap() {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _swapped = !_swapped);
  }

  Offset _cornerOffset(TileCorner c, Size area) {
    const t = VideoCallStage.tileSize;
    final i = widget.insets;
    final left = c == TileCorner.topLeft || c == TileCorner.bottomLeft;
    final top = c == TileCorner.topLeft || c == TileCorner.topRight;
    return Offset(
      left ? i.left : area.width - i.right - t.width,
      top ? i.top : area.height - i.bottom - t.height,
    );
  }

  /// The corner nearest to where the tile would come to rest after a
  /// flick with [velocity].
  TileCorner _nearest(Offset at, Offset velocity, Size area) {
    const t = VideoCallStage.tileSize;
    final rest = at + velocity * 0.15 + Offset(t.width / 2, t.height / 2);
    final left = rest.dx < area.width / 2;
    final top = rest.dy < area.height / 2;
    return switch ((top, left)) {
      (true, true) => TileCorner.topLeft,
      (true, false) => TileCorner.topRight,
      (false, true) => TileCorner.bottomLeft,
      (false, false) => TileCorner.bottomRight,
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final area = box.biggest;
      final local = widget.pip ? null : widget.local;
      final localBig = _swapped && local != null;
      final tileAt = _drag ?? _cornerOffset(_corner, area);
      final dragging = _drag != null;

      // Both slots are built from the same widgets, big or small, so a
      // swap only changes sizes: the views (and their native renderers)
      // stay, and the change animates.
      Widget slot(
        Key key,
        StageView view, {
        required bool isTile,
        required String label,
      }) => AnimatedPositioned(
        key: key,
        duration: dragging && isTile ? Duration.zero : Durations.medium2,
        curve: Curves.easeOutCubic,
        left: isTile ? tileAt.dx : 0,
        top: isTile ? tileAt.dy : 0,
        width: isTile ? VideoCallStage.tileSize.width : area.width,
        height: isTile ? VideoCallStage.tileSize.height : area.height,
        child: Semantics(
          button: isTile,
          label: isTile ? label : null,
          hint: isTile ? 'Tap to swap. Drag to move.' : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isTile ? _swap : widget.onTap,
            onDoubleTap: isTile || widget.pip
                ? null
                : () => setState(() => _cover = !_cover),
            onPanStart: isTile ? (_) => setState(() => _drag = tileAt) : null,
            onPanUpdate: isTile
                ? (d) => setState(() => _drag = _drag! + d.delta)
                : null,
            onPanEnd: isTile
                ? (d) => setState(() {
                    _corner = _nearest(
                      _drag!,
                      d.velocity.pixelsPerSecond,
                      area,
                    );
                    _drag = null;
                  })
                : null,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: isTile ? Radii.mediumAll : BorderRadius.zero,
                border: Border.all(
                  color: isTile ? Colors.white24 : Colors.transparent,
                ),
              ),
              child: ClipRRect(
                borderRadius: isTile ? Radii.mediumAll : BorderRadius.zero,
                child: ColoredBox(
                  color: Colors.black,
                  child: view(isTile || _cover),
                ),
              ),
            ),
          ),
        ),
      );

      const remoteKey = ValueKey('stage-remote');
      const localKey = ValueKey('stage-local');
      return Stack(
        children: [
          // The big one first, the tile on top. Keys keep each view (and its
          // renderer) when they trade places.
          if (localBig) ...[
            slot(localKey, local, isTile: false, label: 'Your camera'),
            slot(
              remoteKey,
              widget.remote,
              isTile: true,
              label: "The other side's video",
            ),
          ] else ...[
            slot(remoteKey, widget.remote, isTile: false, label: ''),
            if (local != null)
              slot(localKey, local, isTile: true, label: 'Your camera'),
          ],
        ],
      );
    },
  );
}
