import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Shapes the crop can be held to.
enum CropAspect {
  free('Free'),
  original('Original'),
  square('Square'),
  r4x3('4:3'),
  r3x4('3:4'),
  r16x9('16:9'),
  r9x16('9:16');

  const CropAspect(this.label);

  final String label;

  /// Width/height, for a picture of [pictureRatio] (width/height); null
  /// for any shape.
  double? ratio(double pictureRatio) => switch (this) {
    free => null,
    original => pictureRatio,
    square => 1,
    r4x3 => 4 / 3,
    r3x4 => 3 / 4,
    r16x9 => 16 / 9,
    r9x16 => 9 / 16,
  };

  /// The same shape, the other way round (after a quarter turn).
  CropAspect get turned => switch (this) {
    r4x3 => r3x4,
    r3x4 => r4x3,
    r16x9 => r9x16,
    r9x16 => r16x9,
    _ => this,
  };
}

/// The largest rect of [ratio] (width/height, in pixels) that fits a
/// picture of [pictureRatio], centred where [around] is as far as it can
/// be. In and out as fractions of the picture.
Rect fitCropRatio(Rect around, double ratio, double pictureRatio) {
  // In units of the picture's height: the picture is pictureRatio × 1.
  final w = math.min(pictureRatio, ratio);
  final h = w / ratio;
  final fw = w / pictureRatio;
  final cx = around.center.dx.clamp(fw / 2, 1 - fw / 2);
  final cy = around.center.dy.clamp(h / 2, 1 - h / 2);
  return Rect.fromCenter(center: Offset(cx, cy), width: fw, height: h);
}

/// The crop frame over a picture: drag a corner or an edge to resize, the
/// middle to move. [rect] is in fractions of the picture this widget
/// covers; with a [ratio] (width/height) the corners keep that shape and
/// the edges don't drag.
class CropBox extends StatefulWidget {
  const CropBox({
    super.key,
    required this.rect,
    required this.onChanged,
    this.ratio,
  });

  final Rect rect;
  final double? ratio;
  final ValueChanged<Rect> onChanged;

  /// The smallest the crop can get, in screen pixels.
  static const minSide = 48.0;

  @override
  State<CropBox> createState() => _CropBoxState();
}

/// What a drag holds: a corner or edge (by which sides it moves), or the
/// whole frame.
typedef _Grip = ({bool left, bool top, bool right, bool bottom});

class _CropBoxState extends State<CropBox> {
  static const _cornerReach = 28.0;
  static const _edgeReach = 20.0;

  Size _size = Size.zero;
  _Grip? _grip;
  bool _moving = false;
  Rect _startRect = Rect.zero;
  Offset _startPoint = Offset.zero;

  Rect get _px => Rect.fromLTRB(
    widget.rect.left * _size.width,
    widget.rect.top * _size.height,
    widget.rect.right * _size.width,
    widget.rect.bottom * _size.height,
  );

  void _onStart(DragStartDetails d) {
    final r = _px;
    final p = d.localPosition;
    _startRect = r;
    _startPoint = p;
    _moving = false;
    _grip = null;
    bool near(double a, double b, double reach) => (a - b).abs() <= reach;
    final nearLeft = near(p.dx, r.left, _cornerReach);
    final nearRight = near(p.dx, r.right, _cornerReach);
    final nearTop = near(p.dy, r.top, _cornerReach);
    final nearBottom = near(p.dy, r.bottom, _cornerReach);
    if ((nearLeft || nearRight) && (nearTop || nearBottom)) {
      _grip = (
        left: nearLeft,
        top: nearTop,
        right: !nearLeft && nearRight,
        bottom: !nearTop && nearBottom,
      );
      return;
    }
    if (widget.ratio == null) {
      final inX = p.dx > r.left && p.dx < r.right;
      final inY = p.dy > r.top && p.dy < r.bottom;
      if (inY && near(p.dx, r.left, _edgeReach)) {
        _grip = (left: true, top: false, right: false, bottom: false);
      } else if (inY && near(p.dx, r.right, _edgeReach)) {
        _grip = (left: false, top: false, right: true, bottom: false);
      } else if (inX && near(p.dy, r.top, _edgeReach)) {
        _grip = (left: false, top: true, right: false, bottom: false);
      } else if (inX && near(p.dy, r.bottom, _edgeReach)) {
        _grip = (left: false, top: false, right: false, bottom: true);
      }
      if (_grip != null) return;
    }
    _moving = r.contains(p);
  }

  void _onUpdate(DragUpdateDetails d) {
    final delta = d.localPosition - _startPoint;
    final Rect next;
    if (_moving) {
      final r = _startRect;
      final dx = delta.dx.clamp(-r.left, _size.width - r.right);
      final dy = delta.dy.clamp(-r.top, _size.height - r.bottom);
      next = r.shift(Offset(dx, dy));
    } else if (_grip case final grip?) {
      next = widget.ratio == null
          ? _resizeFree(grip, delta)
          : _resizeLocked(grip, delta, widget.ratio!);
    } else {
      return;
    }
    widget.onChanged(
      Rect.fromLTRB(
        next.left / _size.width,
        next.top / _size.height,
        next.right / _size.width,
        next.bottom / _size.height,
      ),
    );
  }

  Rect _resizeFree(_Grip g, Offset delta) {
    final r = _startRect;
    const min = CropBox.minSide;
    var left = r.left, top = r.top, right = r.right, bottom = r.bottom;
    if (g.left) left = (r.left + delta.dx).clamp(0, r.right - min);
    if (g.right) right = (r.right + delta.dx).clamp(r.left + min, _size.width);
    if (g.top) top = (r.top + delta.dy).clamp(0, r.bottom - min);
    if (g.bottom) {
      bottom = (r.bottom + delta.dy).clamp(r.top + min, _size.height);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// A corner dragged with the shape held: the opposite corner stays put.
  Rect _resizeLocked(_Grip g, Offset delta, double ratio) {
    final r = _startRect;
    final anchor = Offset(g.left ? r.right : r.left, g.top ? r.bottom : r.top);
    final corner =
        Offset(g.left ? r.left : r.right, g.top ? r.top : r.bottom) + delta;
    // Whichever way the drag goes further sets the size.
    var w = math.max(
      (corner.dx - anchor.dx).abs(),
      (corner.dy - anchor.dy).abs() * ratio,
    );
    final maxW = g.left ? anchor.dx : _size.width - anchor.dx;
    final maxH = g.top ? anchor.dy : _size.height - anchor.dy;
    final minW = math.max(CropBox.minSide, CropBox.minSide * ratio);
    w = math.min(math.max(w, minW), math.min(maxW, maxH * ratio));
    final h = w / ratio;
    return Rect.fromPoints(
      anchor,
      Offset(anchor.dx + (g.left ? -w : w), anchor.dy + (g.top ? -h : h)),
    );
  }

  void _onEnd([Object? _]) {
    _grip = null;
    _moving = false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _size = box.biggest;
      return Semantics(
        label:
            'Crop area. Drag the corners or edges to resize, the middle '
            'to move',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: _onStart,
          onPanUpdate: _onUpdate,
          onPanEnd: _onEnd,
          onPanCancel: _onEnd,
          child: CustomPaint(size: _size, painter: _CropPainter(_px)),
        ),
      );
    },
  );
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.rect);

  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) {
    // Dim what's cut away.
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(rect),
      Paint()..color = Colors.black.withValues(alpha: 0.6),
    );
    // Thirds, to line things up.
    final grid = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    for (final f in [1 / 3, 2 / 3]) {
      final x = rect.left + rect.width * f;
      final y = rect.top + rect.height * f;
      canvas
        ..drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid)
        ..drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
    }
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    // Corner grips.
    final grip = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.square;
    final arm = math.min(20.0, math.min(rect.width, rect.height) / 3);
    for (final (corner, dx, dy) in [
      (rect.topLeft, 1.0, 1.0),
      (rect.topRight, -1.0, 1.0),
      (rect.bottomLeft, 1.0, -1.0),
      (rect.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx + dx * arm, corner.dy)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx, corner.dy + dy * arm),
        grip,
      );
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.rect != rect;
}
