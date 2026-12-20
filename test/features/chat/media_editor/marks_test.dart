import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  StrokeMark dot(double x) =>
      StrokeMark(points: [Offset(x, x)], color: Colors.red, width: 0.01);

  group('EditState', () {
    test('is the original until something is done', () {
      expect(const EditState().isOriginal, isTrue);
      expect(EditState(marks: [dot(0.1)]).isOriginal, isFalse);
      expect(
        const EditState(crop: Rect.fromLTRB(0.1, 0, 1, 1)).isOriginal,
        isFalse,
      );
      expect(const EditState(quarterTurns: 1).isOriginal, isFalse);
    });

    test('copyWith keeps turns within one round', () {
      expect(const EditState().copyWith(quarterTurns: 5).quarterTurns, 1);
      expect(const EditState().copyWith(quarterTurns: -1).quarterTurns, 3);
    });
  });

  group('EditHistory', () {
    final a = EditState(marks: [dot(0.1)]);
    final b = EditState(marks: [dot(0.1), dot(0.2)]);
    final c = b.copyWith(crop: const Rect.fromLTRB(0, 0, 0.5, 0.5));

    test('starts empty, with nothing to undo or redo', () {
      const h = EditHistory();
      expect(h.isEmpty, isTrue);
      expect(h.canUndo || h.canRedo, isFalse);
      expect(identical(h.undone(), h), isTrue);
      expect(identical(h.redone(), h), isTrue);
    });

    test('undo and redo go back and forth, crops included', () {
      final h = const EditHistory().push(a).push(b).push(c);
      expect(h.state.crop, c.crop);

      final back = h.undone();
      expect(back.state, same(b));
      expect(back.state.crop, EditState.fullCrop);
      expect(back.canRedo, isTrue);
      final start = back.undone().undone();
      expect(start.state.isOriginal, isTrue);
      expect(start.canUndo, isFalse);
      expect(start.isEmpty, isFalse, reason: 'redo still has them');

      final forward = start.redone().redone().redone();
      expect(forward.state, same(c));
      expect(forward.canRedo, isFalse);
      expect(forward.undo, h.undo);
    });

    test('a new change drops what was undone', () {
      final h = const EditHistory().push(a).push(b).undone().push(c);
      expect(h.state, same(c));
      expect(h.canRedo, isFalse);
      expect(h.undone().state, same(a));
    });

    test('pushing the same state is no step', () {
      final h = const EditHistory().push(a);
      expect(identical(h.push(a), h), isTrue);
    });

    test('withState replaces without a step, keeping redo', () {
      final h = const EditHistory().push(a).push(b).undone();
      final live = h.withState(c);
      expect(live.state, same(c));
      expect(live.undo, h.undo);
      expect(live.redo, h.redo);
      // A gesture ends: one step from where it started.
      final done = live.withState(a).push(c);
      expect(done.undone().state, same(a));
      expect(done.canRedo, isFalse);
    });
  });
}
