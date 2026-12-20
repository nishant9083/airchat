import 'dart:math' as math;

import 'package:airchat/features/chat/media_editor/crop_box.dart';
import 'package:airchat/features/chat/media_editor/photo_frame.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const photo = Size(400, 200);

  void expectOffset(Offset actual, Offset expected) {
    expect(actual.dx, closeTo(expected.dx, 1e-9), reason: '$actual');
    expect(actual.dy, closeTo(expected.dy, 1e-9), reason: '$actual');
  }

  void expectRect(Rect actual, Rect expected) {
    for (final (a, e) in [
      (actual.left, expected.left),
      (actual.top, expected.top),
      (actual.right, expected.right),
      (actual.bottom, expected.bottom),
    ]) {
      expect(a, closeTo(e, 1e-9), reason: '$actual vs $expected');
    }
  }

  group('PhotoFrame', () {
    test('uncropped and unturned, touches land where they are', () {
      const frame = PhotoFrame(photo);
      expect(frame.outputPixels, photo);
      expect(frame.relativeWidth, 1);
      expectOffset(
        frame.toPhoto(const Offset(30, 40), photo),
        const Offset(30, 40),
      );
    });

    test('a crop shows part of the photo larger', () {
      const frame = PhotoFrame(photo, crop: Rect.fromLTRB(0.5, 0, 1, 1));
      expect(frame.outputPixels, const Size(200, 200));
      expect(frame.relativeWidth, 0.5);
      // Shown 100 × 100: the whole photo would be 200 × 100.
      const out = Size(100, 100);
      expect(frame.photoCanvas(out), const Size(200, 100));
      // The top left of the result is the middle of the photo's top.
      expectOffset(frame.toPhoto(Offset.zero, out), const Offset(100, 0));
      expectOffset(
        frame.toPhoto(const Offset(100, 100), out),
        const Offset(200, 100),
      );
    });

    test('a quarter turn stands the photo up', () {
      const frame = PhotoFrame(photo, quarterTurns: 1);
      expect(frame.outputPixels, const Size(200, 400));
      expect(frame.aspectRatio, 0.5);
      const out = Size(200, 400);
      // Turned clockwise, the photo's bottom-left corner is now top left.
      expectOffset(frame.toPhoto(Offset.zero, out), const Offset(0, 200));
      expectOffset(frame.toPhoto(const Offset(200, 0), out), Offset.zero);
      expectOffset(
        frame.toPhoto(const Offset(100, 200), out),
        const Offset(200, 100),
      );
    });

    test('apply draws where toPhoto points back to', () {
      const frame = PhotoFrame(
        photo,
        crop: Rect.fromLTRB(0.25, 0.1, 0.75, 0.9),
        quarterTurns: 3,
      );
      final out = Size(frame.outputPixels.width, frame.outputPixels.height);
      // Build apply's transform by hand and check it inverts toPhoto.
      final keep = Rect.fromLTRB(100, 20, 300, 180);
      for (final local in [
        Offset.zero,
        Offset(out.width, 0),
        Offset(out.width / 3, out.height / 4),
      ]) {
        final p = frame.toPhoto(local, out);
        // Forward: translate to centre, turn three quarters, move back.
        final v = p - keep.center;
        const angle = 3 * math.pi / 2;
        final turned = Offset(
          v.dx * math.cos(angle) - v.dy * math.sin(angle),
          v.dx * math.sin(angle) + v.dy * math.cos(angle),
        );
        expectOffset(turned + Offset(out.width / 2, out.height / 2), local);
      }
    });
  });

  group('turnRect', () {
    const r = Rect.fromLTRB(0.1, 0.2, 0.5, 0.6);

    test('a clockwise turn and back is where it started', () {
      expectRect(turnRectAnticlockwise(turnRectClockwise(r)), r);
      expectRect(turnRect(turnRect(r, 1), -1), r);
      expectRect(turnRect(r, 4), r);
    });

    test('a clockwise turn moves the left edge to the top', () {
      expectRect(turnRectClockwise(r), const Rect.fromLTRB(0.4, 0.1, 0.8, 0.5));
    });
  });

  group('fitCropRatio', () {
    test('square in a wide picture fills its height', () {
      // A 2:1 picture: a square is half its width, all its height.
      final r = fitCropRatio(const Rect.fromLTRB(0, 0, 1, 1), 1, 2);
      expectRect(r, const Rect.fromLTRB(0.25, 0, 0.75, 1));
    });

    test('stays inside the picture near an edge', () {
      final r = fitCropRatio(const Rect.fromLTRB(0.9, 0, 1, 1), 1, 2);
      expectRect(r, const Rect.fromLTRB(0.5, 0, 1, 1));
    });

    test('a shape wider than the picture fills its width', () {
      final r = fitCropRatio(const Rect.fromLTRB(0, 0, 1, 1), 16 / 9, 1);
      expect(r.width, closeTo(1, 1e-9));
      expect(r.height, closeTo(9 / 16, 1e-9));
    });
  });
}
