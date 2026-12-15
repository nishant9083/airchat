import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A photo in the viewer: pinch or double-tap to zoom, pan when zoomed.
///
/// It shows at once: the copy the chat bubble already decoded (720 px wide)
/// comes from the image cache, and a sharper one sized for the screen
/// replaces it when ready. Double-tap animates to 2.5x at the tapped point
/// and back. While not zoomed, one-finger drags are reported to the viewer
/// ([onDragUpdate], [onDragEnd]) for drag-to-dismiss; they come through the
/// InteractiveViewer's own gesture so pinching is never stolen by them.
class ZoomableImage extends StatefulWidget {
  const ZoomableImage({
    super.key,
    required this.path,
    required this.onZoomChanged,
    this.onTap,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final String path;
  final ValueChanged<bool> onZoomChanged;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onDragUpdate;
  final ValueChanged<Velocity>? onDragEnd;

  @override
  State<ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<ZoomableImage>
    with SingleTickerProviderStateMixin {
  static const _doubleTapScale = 2.5;
  static const _maxScale = 6.0;

  final _transform = TransformationController();
  late final AnimationController _zoomAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onZoomTick);
  Matrix4Tween? _zoomTween;

  bool _zoomed = false;
  Offset _doubleTapAt = Offset.zero;

  /// A one-finger drag that started while not zoomed: it dismisses.
  bool _dragging = false;

  @override
  void dispose() {
    _zoomAnim.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _onZoomTick() {
    final tween = _zoomTween;
    if (tween == null) return;
    _transform.value = tween.evaluate(
      CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic),
    );
  }

  void _setZoomed(bool zoomed) {
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoomChanged(zoomed);
  }

  void _animateTo(Matrix4 target) {
    _zoomTween = Matrix4Tween(begin: _transform.value, end: target);
    _zoomAnim.forward(from: 0);
  }

  void _onDoubleTap() {
    if (_zoomed) {
      _animateTo(Matrix4.identity());
      _setZoomed(false);
      return;
    }
    final p = _doubleTapAt;
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(
          -p.dx * (_doubleTapScale - 1),
          -p.dy * (_doubleTapScale - 1),
          0,
          1,
        )
        ..scaleByDouble(_doubleTapScale, _doubleTapScale, 1, 1),
    );
    _setZoomed(true);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Sharp enough to zoom in a little, without decoding a 50 MP original.
    final target = math
        .min(4096, media.size.longestSide * media.devicePixelRatio * 2)
        .round();
    final file = File(widget.path);
    final quick = Image(
      image: ResizeImage(FileImage(file), width: 720),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const _Broken(),
    );

    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
      onDoubleTap: _onDoubleTap,
      child: InteractiveViewer(
        transformationController: _transform,
        maxScale: _maxScale,
        panEnabled: _zoomed,
        onInteractionStart: (d) {
          _zoomAnim.stop();
          _dragging = !_zoomed && d.pointerCount == 1;
        },
        onInteractionUpdate: (d) {
          if (!_dragging) return;
          if (d.pointerCount > 1) {
            // A second finger: it's a pinch after all.
            _dragging = false;
            widget.onDragEnd?.call(Velocity.zero);
            return;
          }
          widget.onDragUpdate?.call(d.focalPointDelta);
        },
        onInteractionEnd: (d) {
          if (_dragging) {
            _dragging = false;
            widget.onDragEnd?.call(d.velocity);
            return;
          }
          final scale = _transform.value.getMaxScaleOnAxis();
          if (scale <= 1.01) _transform.value = Matrix4.identity();
          _setZoomed(scale > 1.01);
        },
        child: SizedBox.expand(
          child: Image(
            image: ResizeImage(
              FileImage(file),
              width: target,
              height: target,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            // Until the sharp copy is decoded, the bubble's copy stands in.
            frameBuilder: (_, child, frame, sync) =>
                frame == null && !sync ? quick : child,
            errorBuilder: (_, _, _) => const _Broken(),
          ),
        ),
      ),
    );
  }
}

class _Broken extends StatelessWidget {
  const _Broken();

  @override
  Widget build(BuildContext context) => const Center(
    child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 64),
  );
}
