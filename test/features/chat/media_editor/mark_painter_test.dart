import 'dart:math' as math;

import 'package:airchat/features/chat/media_editor/mark_painter.dart';
import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const size = Size(400, 300);
  const mark = TextMark(
    text: 'Hi',
    color: Colors.white,
    center: Offset(0.5, 0.5),
  );

  group('hitsTextMark', () {
    test('hits the middle, misses far away', () {
      expect(hitsTextMark(mark, size, const Offset(200, 150)), isTrue);
      expect(hitsTextMark(mark, size, const Offset(10, 10)), isFalse);
    });

    test('follows the mark when it moves', () {
      final moved = mark.copyWith(center: const Offset(0.25, 0.25));
      expect(hitsTextMark(moved, size, const Offset(100, 75)), isTrue);
      expect(hitsTextMark(moved, size, const Offset(200, 150)), isFalse);
    });

    test('grows with scale', () {
      // Just outside the unscaled box, to the right.
      final painter = layoutTextMark(mark, size.width);
      final half = textMarkBox(painter, size.width).width / 2;
      painter.dispose();
      final point = Offset(200 + half + 5, 150);
      expect(hitsTextMark(mark, size, point), isFalse);
      expect(hitsTextMark(mark.copyWith(scale: 2), size, point), isTrue);
    });

    test('turns with rotation', () {
      final wide = mark.copyWith(text: 'A long line of text');
      // Along the text, to the right: on it unturned, off it at 90°.
      const point = Offset(260, 150);
      expect(hitsTextMark(wide, size, point), isTrue);
      expect(
        hitsTextMark(wide.copyWith(rotation: math.pi / 2), size, point),
        isFalse,
      );
      // At 90° the text runs down instead.
      expect(
        hitsTextMark(
          wide.copyWith(rotation: math.pi / 2),
          size,
          const Offset(200, 210),
        ),
        isTrue,
      );
    });

    test('slop widens the target', () {
      final painter = layoutTextMark(mark, size.width);
      final half = textMarkBox(painter, size.width).width / 2;
      painter.dispose();
      final point = Offset(200 + half + 5, 150);
      expect(hitsTextMark(mark, size, point), isFalse);
      expect(hitsTextMark(mark, size, point, slop: 10), isTrue);
    });

    test('empty text is never hit', () {
      expect(
        hitsTextMark(mark.copyWith(text: ''), size, const Offset(200, 150)),
        isFalse,
      );
    });
  });

  test('textMarkAt finds the top mark', () {
    final marks = <Mark>[
      mark,
      const StrokeMark(
        points: [Offset(0.5, 0.5)],
        color: Colors.red,
        width: 0.01,
      ),
      mark.copyWith(text: 'Top'),
    ];
    expect(textMarkAt(marks, size, const Offset(200, 150)), 2);
    expect(textMarkAt(marks, size, const Offset(5, 5)), isNull);
  });

  test('contrastOn picks a readable text colour', () {
    expect(contrastOn(Colors.white), Colors.black);
    expect(contrastOn(const Color(0xFFFDD835)), Colors.black);
    expect(contrastOn(Colors.black), Colors.white);
    expect(contrastOn(const Color(0xFF005CAE)), Colors.white);
  });
}
