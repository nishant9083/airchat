import 'dart:ui' show Color, Offset, Rect;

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

/// Everything done to a photo in the editor: the [marks] on it, the part
/// kept ([crop]) and how far it's turned ([quarterTurns]). Immutable.
final class EditState {
  const EditState({
    this.marks = const [],
    this.crop = fullCrop,
    this.quarterTurns = 0,
  });

  /// The whole photo.
  static const fullCrop = Rect.fromLTRB(0, 0, 1, 1);

  final List<Mark> marks;

  /// The part of the photo kept, as fractions of the original (unturned)
  /// photo's width and height.
  final Rect crop;

  /// Clockwise quarter turns (0–3), applied after [crop].
  final int quarterTurns;

  /// Nothing done: the photo as it was.
  bool get isOriginal =>
      marks.isEmpty && crop == fullCrop && quarterTurns % 4 == 0;

  EditState copyWith({List<Mark>? marks, Rect? crop, int? quarterTurns}) =>
      EditState(
        marks: marks ?? this.marks,
        crop: crop ?? this.crop,
        quarterTurns: (quarterTurns ?? this.quarterTurns) % 4,
      );
}

/// A photo's [EditState] with its undo and redo history. Never changed in
/// place: every step makes a new one, so the editor can hand it back and
/// get it again later with nothing lost. The states share their marks, so
/// a long history costs little.
final class EditHistory {
  const EditHistory({
    this.state = const EditState(),
    this.undo = const [],
    this.redo = const [],
  });

  /// The photo as it is now.
  final EditState state;

  /// Earlier states, oldest first; the last is what Undo goes back to.
  final List<EditState> undo;

  /// Undone states, the last undone last; the last is what Redo brings
  /// back.
  final List<EditState> redo;

  List<Mark> get marks => state.marks;

  bool get canUndo => undo.isNotEmpty;
  bool get canRedo => redo.isNotEmpty;

  /// Nothing done and nothing to undo or redo.
  bool get isEmpty => state.isOriginal && undo.isEmpty && redo.isEmpty;

  /// A change to [next]. What was undone can't be redone after it.
  EditHistory push(EditState next) => identical(next, state)
      ? this
      : EditHistory(state: next, undo: [...undo, state]);

  /// [state] replaced without a step of its own: a gesture under way, made
  /// one step with [push] when it ends.
  EditHistory withState(EditState next) =>
      EditHistory(state: next, undo: undo, redo: redo);

  EditHistory undone() => canUndo
      ? EditHistory(
          state: undo.last,
          undo: undo.sublist(0, undo.length - 1),
          redo: [...redo, state],
        )
      : this;

  EditHistory redone() => canRedo
      ? EditHistory(
          state: redo.last,
          undo: [...undo, state],
          redo: redo.sublist(0, redo.length - 1),
        )
      : this;
}
