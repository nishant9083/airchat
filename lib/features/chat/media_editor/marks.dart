import 'dart:ui' show Color, Offset;

/// One mark drawn on a photo in the photo editor: a [StrokeMark] or a
/// [TextMark].
///
/// Positions and sizes are fractions of the photo (0–1 of its width and
/// height), not pixels. That way a mark lines up the same whether the photo
/// is shown small on screen or saved at full size.
/// See docs/features/photo-editor.md.
sealed class Mark {
  const Mark();
}

/// A freehand line from the pen or the highlighter.
final class StrokeMark extends Mark {
  const StrokeMark({
    required this.points,
    required this.color,
    required this.width,
    this.highlighter = false,
  });

  /// The points drawn, in order: dx as a fraction of the photo's width, dy
  /// of its height. A single point is a dot.
  final List<Offset> points;

  final Color color;

  /// Line width as a fraction of the photo's width.
  final double width;

  /// See-through, with square ends, so what's underneath still shows.
  final bool highlighter;
}

/// A piece of text that can be moved, resized and turned.
final class TextMark extends Mark {
  const TextMark({
    required this.text,
    required this.color,
    required this.center,
    this.scale = 1,
    this.rotation = 0,
    this.filled = false,
  });

  final String text;
  final Color color;

  /// Where the middle of the text sits, as fractions of the photo's size.
  final Offset center;

  /// Size relative to the default text size.
  final double scale;

  /// Clockwise turn, in radians.
  final double rotation;

  /// Text on a box of [color] (the text then in black or white, whichever
  /// shows up on it), instead of text in [color] with a shadow.
  final bool filled;

  TextMark copyWith({
    String? text,
    Color? color,
    Offset? center,
    double? scale,
    double? rotation,
    bool? filled,
  }) => TextMark(
    text: text ?? this.text,
    color: color ?? this.color,
    center: center ?? this.center,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    filled: filled ?? this.filled,
  );
}

/// A photo's marks with their undo and redo history. Never changed in
/// place: every step makes a new one, so the editor can hand it back and
/// get it again later with nothing lost. The lists share their marks, so a
/// long history costs little.
final class MarkHistory {
  const MarkHistory({
    this.marks = const [],
    this.undo = const [],
    this.redo = const [],
  });

  /// What's on the photo now.
  final List<Mark> marks;

  /// Earlier [marks], oldest first; the last is what Undo goes back to.
  final List<List<Mark>> undo;

  /// Undone [marks], the last undone last; the last is what Redo brings
  /// back.
  final List<List<Mark>> redo;

  bool get canUndo => undo.isNotEmpty;
  bool get canRedo => redo.isNotEmpty;

  /// Nothing on the photo and nothing to undo or redo.
  bool get isEmpty => marks.isEmpty && undo.isEmpty && redo.isEmpty;

  /// A change to [next]. What was undone can't be redone after it.
  MarkHistory push(List<Mark> next) => identical(next, marks)
      ? this
      : MarkHistory(marks: next, undo: [...undo, marks]);

  /// [marks] replaced without a step of its own: a gesture under way, made
  /// one step with [push] when it ends.
  MarkHistory withMarks(List<Mark> next) =>
      MarkHistory(marks: next, undo: undo, redo: redo);

  MarkHistory undone() => canUndo
      ? MarkHistory(
          marks: undo.last,
          undo: undo.sublist(0, undo.length - 1),
          redo: [...redo, marks],
        )
      : this;

  MarkHistory redone() => canRedo
      ? MarkHistory(
          marks: redo.last,
          undo: [...undo, marks],
          redo: redo.sublist(0, redo.length - 1),
        )
      : this;
}
