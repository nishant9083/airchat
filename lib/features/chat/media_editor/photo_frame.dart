/// How an edited photo is framed: the part kept (crop) and its turn, for
/// drawing it on screen or to a file and for turning touches back into
/// places on the original photo. See docs/features/photo-editor.md.
library;

import 'dart:math' as math;

import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:material_ui/material_ui.dart';

/// [crop] of a photo [photoSize] pixels big, turned [quarterTurns] times
/// clockwise.
///
/// Marks stay in the original photo's frame. To draw, the canvas is moved,
/// turned and clipped ([apply]) and the whole photo with its marks is drawn
/// at [photoCanvas] size; to touch, [toPhoto] undoes that.
class PhotoFrame {
  const PhotoFrame(
    this.photoSize, {
    this.crop = EditState.fullCrop,
    this.quarterTurns = 0,
  });

  PhotoFrame.of(Size photoSize, EditState state)
    : this(photoSize, crop: state.crop, quarterTurns: state.quarterTurns);

  final Size photoSize;
  final Rect crop;
  final int quarterTurns;

  bool get _sideways => quarterTurns.isOdd;

  /// The size of the result in the photo's own pixels: the crop, turned.
  Size get outputPixels {
    final w = crop.width * photoSize.width;
    final h = crop.height * photoSize.height;
    return _sideways ? Size(h, w) : Size(w, h);
  }

  /// Width/height of the result.
  double get aspectRatio => outputPixels.width / outputPixels.height;

  /// The result's width as a fraction of the photo's width: how much
  /// smaller the photo's own widths look once cropped. New marks are sized
  /// by it so a pen looks as thick after a crop as before.
  double get relativeWidth => outputPixels.width / photoSize.width;

  /// The size the whole photo is drawn at when the result is [out] big.
  Size photoCanvas(Size out) => photoSize * (out.width / outputPixels.width);

  /// Sets [canvas] (the result, [out] big) up so that drawing the whole
  /// photo and its marks at [photoCanvas] size gives the result.
  void apply(Canvas canvas, Size out) {
    final p = photoCanvas(out);
    final keep = _scaled(crop, p);
    canvas
      ..translate(out.width / 2, out.height / 2)
      ..rotate(quarterTurns * math.pi / 2)
      ..translate(-keep.center.dx, -keep.center.dy)
      ..clipRect(keep);
  }

  /// Where [local] (a point on the result, [out] big) is on the whole photo
  /// drawn at [photoCanvas] size.
  Offset toPhoto(Offset local, Size out) {
    final keep = _scaled(crop, photoCanvas(out));
    var v = local - Offset(out.width / 2, out.height / 2);
    for (var i = 0; i < quarterTurns; i++) {
      v = Offset(v.dy, -v.dx); // a quarter turn back (anticlockwise)
    }
    return v + keep.center;
  }

  @override
  bool operator ==(Object other) =>
      other is PhotoFrame &&
      other.photoSize == photoSize &&
      other.crop == crop &&
      other.quarterTurns == quarterTurns;

  @override
  int get hashCode => Object.hash(photoSize, crop, quarterTurns);

  static Rect _scaled(Rect fraction, Size size) => Rect.fromLTRB(
    fraction.left * size.width,
    fraction.top * size.height,
    fraction.right * size.width,
    fraction.bottom * size.height,
  );
}

/// [r] (fractions of a picture) where it ends up once the picture is turned
/// a quarter clockwise.
Rect turnRectClockwise(Rect r) =>
    Rect.fromLTRB(1 - r.bottom, r.left, 1 - r.top, r.right);

/// [r] (fractions of a picture) where it ends up once the picture is turned
/// a quarter anticlockwise.
Rect turnRectAnticlockwise(Rect r) =>
    Rect.fromLTRB(r.top, 1 - r.right, r.bottom, 1 - r.left);

/// [r] turned [quarterTurns] times clockwise (negative: anticlockwise).
Rect turnRect(Rect r, int quarterTurns) {
  final turns = quarterTurns % 4;
  for (var i = 0; i < turns; i++) {
    r = turnRectClockwise(r);
  }
  return r;
}
