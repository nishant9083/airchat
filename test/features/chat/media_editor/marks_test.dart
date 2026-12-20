import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  StrokeMark dot(double x) =>
      StrokeMark(points: [Offset(x, x)], color: Colors.red, width: 0.01);

  group('MarkHistory', () {
    final a = [dot(0.1)];
    final b = [dot(0.1), dot(0.2)];
    final c = [dot(0.1), dot(0.3)];

    test('starts empty, with nothing to undo or redo', () {
      const h = MarkHistory();
      expect(h.isEmpty, isTrue);
      expect(h.canUndo || h.canRedo, isFalse);
      expect(identical(h.undone(), h), isTrue);
      expect(identical(h.redone(), h), isTrue);
    });

    test('undo and redo go back and forth', () {
      final h = const MarkHistory().push(a).push(b);
      expect(h.marks, b);

      final back = h.undone();
      expect(back.marks, a);
      expect(back.canRedo, isTrue);
      final twice = back.undone();
      expect(twice.marks, isEmpty);
      expect(twice.canUndo, isFalse);
      expect(twice.isEmpty, isFalse, reason: 'redo still has them');

      final forward = twice.redone().redone();
      expect(forward.marks, b);
      expect(forward.canRedo, isFalse);
      expect(forward.undo, h.undo);
    });

    test('a new change drops what was undone', () {
      final h = const MarkHistory().push(a).push(b).undone().push(c);
      expect(h.marks, c);
      expect(h.canRedo, isFalse);
      expect(h.undone().marks, a);
    });

    test('pushing the same marks is no step', () {
      final h = const MarkHistory().push(a);
      expect(identical(h.push(a), h), isTrue);
    });

    test('withMarks replaces without a step, keeping redo', () {
      final h = const MarkHistory().push(a).push(b).undone();
      final live = h.withMarks(c);
      expect(live.marks, c);
      expect(live.undo, h.undo);
      expect(live.redo, h.redo);
      // A gesture ends: one step from where it started.
      final done = live.withMarks(a).push(c);
      expect(done.undone().marks, a);
      expect(done.canRedo, isFalse);
    });
  });
}
