/// Drawing and hit testing for photo-editor [Mark]s. The editor screen and
/// the saved photo both draw with these, so what's saved matches what was
/// on screen. See docs/features/photo-editor.md.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:material_ui/material_ui.dart';

/// Default font size of a [TextMark], as a fraction of the photo's width,
/// before the mark's own scale.
const textMarkFontFraction = 0.07;

/// Text wraps at this fraction of the photo's width (before scale).
const _textWrapFraction = 0.85;

/// Draws [marks] in order over a photo drawn at [size].
void paintMarks(Canvas canvas, Size size, Iterable<Mark> marks) {
  for (final mark in marks) {
    switch (mark) {
      case StrokeMark():
        paintStrokeMark(canvas, size, mark);
      case TextMark():
        paintTextMark(canvas, size, mark);
    }
  }
}

Offset _toCanvas(Offset fraction, Size size) =>
    Offset(fraction.dx * size.width, fraction.dy * size.height);

void paintStrokeMark(Canvas canvas, Size size, StrokeMark mark) {
  if (mark.points.isEmpty) return;
  final paint = Paint()
    ..color = mark.highlighter
        ? mark.color.withValues(alpha: mark.color.a * 0.4)
        : mark.color
    ..strokeWidth = mark.width * size.width
    ..style = PaintingStyle.stroke
    ..strokeCap = mark.highlighter ? StrokeCap.square : StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  final points = [for (final p in mark.points) _toCanvas(p, size)];
  if (points.length == 1) {
    canvas.drawPoints(ui.PointMode.points, points, paint);
    return;
  }
  // Smooth the line: curve through the midpoints between touch samples.
  // One path, drawn once, so a highlighter doesn't darken where it crosses
  // itself.
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length - 1; i++) {
    final mid = Offset.lerp(points[i], points[i + 1], 0.5)!;
    path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
  }
  path.lineTo(points.last.dx, points.last.dy);
  canvas.drawPath(path, paint);
}

/// Black or white, whichever reads better on [background].
Color contrastOn(Color background) =>
    background.computeLuminance() > 0.45 ? Colors.black : Colors.white;

/// The style [mark]'s text is drawn in, at [fontSize] logical pixels.
/// The editor's text field uses it too, so typing looks like the result.
TextStyle textMarkStyle(TextMark mark, double fontSize) => TextStyle(
  fontSize: fontSize,
  height: 1.2,
  fontWeight: FontWeight.w600,
  color: mark.filled ? contrastOn(mark.color) : mark.color,
  shadows: mark.filled
      ? null
      : [
          Shadow(
            blurRadius: fontSize * 0.15,
            color: Colors.black.withValues(alpha: 0.6),
          ),
        ],
);

/// [mark]'s text laid out for a photo [photoWidth] wide, before scale and
/// turn. Dispose it after use.
TextPainter layoutTextMark(TextMark mark, double photoWidth) {
  final fontSize = textMarkFontFraction * photoWidth;
  return TextPainter(
    text: TextSpan(text: mark.text, style: textMarkStyle(mark, fontSize)),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: math.max(1, photoWidth * _textWrapFraction));
}

/// The box around laid-out text [painter], centred on zero: where a filled
/// mark's background goes, and what a touch has to land in.
Rect textMarkBox(TextPainter painter, double photoWidth) {
  final fontSize = textMarkFontFraction * photoWidth;
  return Rect.fromCenter(
    center: Offset.zero,
    width: painter.width + fontSize * 0.6,
    height: painter.height + fontSize * 0.3,
  );
}

void paintTextMark(Canvas canvas, Size size, TextMark mark) {
  if (mark.text.isEmpty) return;
  final painter = layoutTextMark(mark, size.width);
  final center = _toCanvas(mark.center, size);
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..rotate(mark.rotation)
    ..scale(mark.scale);
  if (mark.filled) {
    final fontSize = textMarkFontFraction * size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        textMarkBox(painter, size.width),
        Radius.circular(fontSize * 0.3),
      ),
      Paint()..color = mark.color,
    );
  }
  painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
  canvas.restore();
  painter.dispose();
}

/// Whether [point] (in canvas pixels, photo drawn at [size]) lands on
/// [mark]. [slop] widens the target, in canvas pixels, for fingers.
bool hitsTextMark(TextMark mark, Size size, Offset point, {double slop = 0}) {
  if (mark.text.isEmpty) return false;
  // Undo the mark's move, turn and scale to get the point in the text's
  // own frame.
  final d = point - _toCanvas(mark.center, size);
  final cos = math.cos(-mark.rotation);
  final sin = math.sin(-mark.rotation);
  final local =
      Offset(d.dx * cos - d.dy * sin, d.dx * sin + d.dy * cos) / mark.scale;
  final painter = layoutTextMark(mark, size.width);
  final box = textMarkBox(painter, size.width).inflate(slop / mark.scale);
  painter.dispose();
  return box.contains(local);
}

/// The index in [marks] of the top text mark under [point], or null.
int? textMarkAt(List<Mark> marks, Size size, Offset point, {double slop = 0}) {
  for (var i = marks.length - 1; i >= 0; i--) {
    final mark = marks[i];
    if (mark is TextMark && hitsTextMark(mark, size, point, slop: slop)) {
      return i;
    }
  }
  return null;
}

/// Draws [photo] filling [size], then [marks] on top.
void paintPhotoWithMarks(
  Canvas canvas,
  Size size,
  ui.Image photo,
  Iterable<Mark> marks,
) {
  paintPhoto(canvas, size, photo);
  paintMarks(canvas, size, marks);
}

/// Draws [photo] stretched to [size] (callers keep its aspect ratio).
void paintPhoto(Canvas canvas, Size size, ui.Image photo) {
  canvas.drawImageRect(
    photo,
    Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );
}
