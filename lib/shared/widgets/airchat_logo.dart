import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// AirChat's brand colours. The blue is the logo's, and it is also the
/// seed of the app's theme (`AirChatTheme.brandSeed`).
abstract final class Brand {
  /// The logo blue: icon backgrounds, splash screens, the mark itself.
  static const blue = Color(0xFF005CAE);
}

/// How [AirChatLogoPainter] lays the mark out.
enum LogoStyle {
  /// A full-bleed blue square with the white mark (iOS, legacy Android).
  /// The platform rounds the corners.
  square,

  /// A blue rounded square with margins and a soft shadow, transparent
  /// around it (macOS, Windows, Linux, tray, in-app).
  tile,

  /// The white mark alone, wifi in blue, on transparent (Android adaptive
  /// foreground, splash screens).
  mark,

  /// The mark as a silhouette: white, with the wifi cut out (Android
  /// themed icons, notification icons).
  silhouette,
}

/// Paints the AirChat logo: a chat bubble with wifi arcs.
///
/// The one drawing every icon and splash image is rendered from (see
/// tool/brand/generate_brand_test.dart), and the logo shown in the app.
class AirChatLogoPainter extends CustomPainter {
  const AirChatLogoPainter({
    this.style = LogoStyle.tile,
    this.markSize = 0.62,
    this.color = Brand.blue,
    this.shadow = true,
    this.tileShare = defaultTileShare,
  });

  final LogoStyle style;

  /// The mark's height as a share of the canvas.
  final double markSize;

  /// The blue: background, and the wifi arcs on the white bubble.
  final Color color;

  /// A soft shadow under the [LogoStyle.tile] (macOS style).
  final bool shadow;

  /// The tile's share of the canvas; small icons (16–32 px) use more of
  /// it.
  final double tileShare;

  /// The design grid is 1024 units square; the mark spans this box in it.
  static const _markTop = 187.0;
  static const _markBottom = 838.0;
  static const _markLeft = 218.0;
  static const _markRight = 805.0;

  /// The tile's share of the canvas, and its corner radius (macOS grid:
  /// 824 of 1024, radius 185).
  static const defaultTileShare = 824 / 1024;
  static const _tileRadius = 185 / 824;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    var area = Rect.fromLTWH(0, 0, side, side);
    switch (style) {
      case LogoStyle.square:
        canvas.drawRect(area, Paint()..color = color);
      case LogoStyle.tile:
        final inset = side * (1 - tileShare) / 2;
        area = area.deflate(inset);
        final tile = RRect.fromRectAndRadius(
          area,
          Radius.circular(area.width * _tileRadius),
        );
        if (shadow) {
          canvas.drawRRect(
            tile.shift(Offset(0, side * 0.012)),
            Paint()
              ..color = const Color(0x40000000)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * 0.014),
          );
        }
        canvas.drawRRect(tile, Paint()..color = color);
      case LogoStyle.mark || LogoStyle.silhouette:
        break;
    }
    _mark(canvas, area);
    canvas.restore();
  }

  /// The bubble and wifi, centred in [area], [markSize] of the canvas tall
  /// (of the tile, for tiles).
  void _mark(Canvas canvas, Rect area) {
    const markHeight = _markBottom - _markTop;
    final scale = area.height * markSize / markHeight;
    const centre = Offset(
      (_markLeft + _markRight) / 2,
      (_markTop + _markBottom) / 2,
    );
    canvas.save();
    canvas.translate(area.center.dx, area.center.dy);
    canvas.scale(scale);
    canvas.translate(-centre.dx, -centre.dy);

    final cutout = style == LogoStyle.silhouette;
    if (cutout) canvas.saveLayer(null, Paint());
    canvas.drawPath(bubblePath(), Paint()..color = const Color(0xFFFFFFFF));
    final wifi = Paint()
      ..color = color
      ..blendMode = cutout ? BlendMode.clear : BlendMode.srcOver;
    _wifi(canvas, wifi);
    if (cutout) canvas.restore();
    canvas.restore();
  }

  /// The speech bubble, in the 1024 design grid.
  static Path bubblePath() {
    final body = Path()
      ..addRRect(
        RRect.fromLTRBR(
          _markLeft,
          _markTop,
          _markRight,
          740,
          const Radius.circular(172),
        ),
      );
    final tail = Path()
      ..moveTo(300, 640)
      ..lineTo(300, 810)
      ..quadraticBezierTo(300, 846, 332, 828)
      ..lineTo(492, 730)
      ..close();
    return Path.combine(PathOperation.union, body, tail);
  }

  /// Three arcs and a dot, in the 1024 design grid.
  static void _wifi(Canvas canvas, Paint paint) {
    const centre = Offset(512, 606);
    final stroke = Paint()
      ..color = paint.color
      ..blendMode = paint.blendMode
      ..style = PaintingStyle.stroke
      ..strokeWidth = 44
      ..strokeCap = StrokeCap.round;
    for (final radius in [104.0, 196.0, 288.0]) {
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: radius),
        -math.pi * 3 / 4,
        math.pi / 2,
        false,
        stroke,
      );
    }
    canvas.drawCircle(
      centre,
      35,
      Paint()
        ..color = paint.color
        ..blendMode = paint.blendMode,
    );
  }

  @override
  bool shouldRepaint(AirChatLogoPainter old) =>
      old.style != style ||
      old.markSize != markSize ||
      old.color != color ||
      old.shadow != shadow ||
      old.tileShare != tileShare;
}

/// The AirChat logo as a widget: the blue tile with the white bubble.
class AirChatLogo extends StatelessWidget {
  const AirChatLogo({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'AirChat',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: AirChatLogoPainter(shadow: false)),
    ),
  );
}
