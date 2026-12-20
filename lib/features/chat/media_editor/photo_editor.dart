import 'dart:async';
import 'dart:ui' as ui;

import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/chat/media_editor/mark_painter.dart';
import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The result of editing a photo: the file to send, and the marks with
/// their undo and redo history, to open it again with everything still
/// editable.
///
/// With no marks [path] is the original photo; with marks unchanged (only
/// undone and redone back) it's the copy the editor was opened with.
typedef PhotoEdit = ({String path, MarkHistory history});

/// Opens the photo at [path] (the original) in the photo editor, to draw
/// and write on it before sending, starting from [history] (an earlier
/// edit of it, whose saved copy is [editedPath]). Completes with the
/// result, or null if the user cancelled or changed nothing. The original
/// file is never changed. See docs/features/photo-editor.md.
Future<PhotoEdit?> showPhotoEditor(
  BuildContext context, {
  required String path,
  String? editedPath,
  MarkHistory history = const MarkHistory(),
}) => Navigator.of(context).push<PhotoEdit>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) =>
        PhotoEditor(path: path, editedPath: editedPath, history: history),
  ),
);

/// What a touch on the photo does.
enum EditorTool { pen, highlighter, text }

/// Colours to draw and write in.
const editorColors = <Color>[
  Colors.white,
  Colors.black,
  Color(0xFFE53935), // red
  Color(0xFFFB8C00), // orange
  Color(0xFFFDD835), // yellow
  Color(0xFF43A047), // green
  Color(0xFF29B6F6), // light blue
  Color(0xFF005CAE), // AirChat blue
  Color(0xFF8E24AA), // purple
  Color(0xFFEC407A), // pink
];

/// Pen width range, as fractions of the photo's width. The highlighter is
/// [_highlighterFactor] times wider.
const _minPenWidth = 0.004;
const _maxPenWidth = 0.035;
const _highlighterFactor = 3.0;

/// How far outside a text mark a touch still grabs it, in screen pixels.
const _textSlop = 12.0;

/// A text mark being typed: a new one at [center], or mark [index] being
/// changed.
class _TextEdit {
  _TextEdit({this.index, required this.center, required String text})
    : controller = TextEditingController(text: text);

  final int? index;
  final Offset center;
  final TextEditingController controller;
  final focus = FocusNode();

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

class PhotoEditor extends StatefulWidget {
  const PhotoEditor({
    super.key,
    required this.path,
    this.editedPath,
    this.history = const MarkHistory(),
  });

  /// The original photo.
  final String path;

  /// The copy saved by an earlier edit, if any: [history]'s marks drawn on
  /// [path].
  final String? editedPath;

  /// Marks, undo and redo from an earlier edit, to start with.
  final MarkHistory history;

  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<PhotoEditor> {
  ui.Image? _photo;
  bool _loadFailed = false;
  bool _saving = false;

  /// What's on the photo, with undo and redo. Each change makes a new
  /// list of marks (never changed in place) and a new history.
  late MarkHistory _history = widget.history;

  List<Mark> get _marks => _history.marks;

  /// Replaces the marks without an undo step (during a gesture).
  set _marks(List<Mark> marks) => _history = _history.withMarks(marks);

  EditorTool _tool = EditorTool.pen;
  Color _color = editorColors[2];
  double _penWidth = 0.01;
  bool _filled = false;

  /// The size the photo is shown at, for turning touches into fractions.
  Size _canvas = Size.zero;

  /// The stroke being drawn, as fractions of the photo.
  List<Offset>? _drawing;

  /// The text mark being moved, resized or turned: its index, how it was
  /// when the gesture started, where the gesture started, and the marks
  /// from before (to undo to).
  int? _moving;
  TextMark? _movingFrom;
  Offset _gestureStart = Offset.zero;
  List<Mark>? _beforeGesture;

  _TextEdit? _editing;

  bool get _changed => !identical(_history, widget.history) || _editing != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final photo = await decodePhoto(widget.path);
      if (!mounted) {
        photo.dispose();
        return;
      }
      setState(() => _photo = photo);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  @override
  void dispose() {
    _photo?.dispose();
    _editing?.dispose();
    super.dispose();
  }

  Offset _fraction(Offset local) =>
      Offset(local.dx / _canvas.width, local.dy / _canvas.height);

  /// A change, as one undo step.
  void _commit(List<Mark> marks) => _history = _history.push(marks);

  void _undoLast() {
    if (!_history.canUndo || _editing != null) return;
    setState(() => _history = _history.undone());
  }

  void _redoLast() {
    if (!_history.canRedo || _editing != null) return;
    setState(() => _history = _history.redone());
  }

  // Touches on the photo.

  void _onScaleStart(ScaleStartDetails d) {
    if (_editing != null) return;
    final hit = textMarkAt(_marks, _canvas, d.localFocalPoint, slop: _textSlop);
    if (hit != null) {
      _moving = hit;
      _movingFrom = _marks[hit] as TextMark;
      _gestureStart = d.localFocalPoint;
      // A gesture can restart mid-way (a second finger lands); keep the
      // marks from before the first start so one undo undoes it all.
      _beforeGesture ??= _marks;
      return;
    }
    if (_tool != EditorTool.text && d.pointerCount == 1) {
      setState(() => _drawing = [_fraction(d.localFocalPoint)]);
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_moving case final i?) {
      final from = _movingFrom!;
      final moved = d.localFocalPoint - _gestureStart;
      setState(() {
        _marks = [..._marks]
          ..[i] = from.copyWith(
            center:
                from.center +
                Offset(moved.dx / _canvas.width, moved.dy / _canvas.height),
            scale: (from.scale * d.scale).clamp(0.3, 8.0),
            rotation: from.rotation + d.rotation,
          );
      });
      return;
    }
    final drawing = _drawing;
    if (drawing == null) return;
    if (d.pointerCount > 1) {
      // A second finger: that's not drawing.
      setState(() => _drawing = null);
      return;
    }
    final point = _fraction(d.localFocalPoint);
    // Skip samples too close to matter; they only make the path heavier.
    if ((point - drawing.last).distance > 0.001) {
      setState(() => drawing.add(point));
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (_moving != null) {
      final before = _beforeGesture!;
      _moving = null;
      _movingFrom = null;
      // Only the last finger lifting ends the gesture.
      if (d.pointerCount == 0) {
        _beforeGesture = null;
        // The whole gesture as one step, from where it started.
        final moved = _marks;
        if (!identical(before, moved)) {
          setState(() => _history = _history.withMarks(before).push(moved));
        }
      }
      return;
    }
    final drawing = _drawing;
    if (drawing == null) return;
    setState(() {
      _drawing = null;
      _commit([..._marks, _strokeFrom(drawing)]);
    });
  }

  StrokeMark _strokeFrom(List<Offset> points) => StrokeMark(
    points: List.unmodifiable(points),
    color: _color,
    width: _tool == EditorTool.highlighter
        ? _penWidth * _highlighterFactor
        : _penWidth,
    highlighter: _tool == EditorTool.highlighter,
  );

  void _onTapUp(TapUpDetails d) {
    if (_editing != null) return;
    final hit = textMarkAt(_marks, _canvas, d.localPosition, slop: _textSlop);
    if (hit != null) {
      _startEditing(hit);
    } else if (_tool == EditorTool.text) {
      _startNewText(_fraction(d.localPosition));
    } else {
      // A tap with the pen is a dot.
      setState(
        () => _commit([
          ..._marks,
          _strokeFrom([_fraction(d.localPosition)]),
        ]),
      );
    }
  }

  // Text.

  void _startNewText(Offset center) {
    setState(() {
      _tool = EditorTool.text;
      _editing = _TextEdit(center: center, text: '');
    });
  }

  void _startEditing(int index) {
    final mark = _marks[index] as TextMark;
    setState(() {
      _tool = EditorTool.text;
      _color = mark.color;
      _filled = mark.filled;
      _editing = _TextEdit(index: index, center: mark.center, text: mark.text);
    });
  }

  /// Puts the typed text on the photo. Empty text removes the mark.
  void _finishText() {
    final edit = _editing;
    if (edit == null) return;
    final text = edit.controller.text.trim();
    setState(() {
      _editing = null;
      if (edit.index case final i?) {
        final old = _marks[i] as TextMark;
        if (text.isEmpty) {
          _commit([..._marks]..removeAt(i));
        } else if (text != old.text ||
            _color != old.color ||
            _filled != old.filled) {
          _commit(
            [..._marks]
              ..[i] = old.copyWith(text: text, color: _color, filled: _filled),
          );
        }
      } else if (text.isNotEmpty) {
        _commit([
          ..._marks,
          TextMark(
            text: text,
            color: _color,
            center: edit.center,
            filled: _filled,
          ),
        ]);
      }
    });
    // Let the field's last frame go before its controller does.
    WidgetsBinding.instance.addPostFrameCallback((_) => edit.dispose());
  }

  // Leaving.

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('Your drawing on this photo will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _done() async {
    _finishText();
    final photo = _photo;
    final history = _history;
    if (photo == null || identical(history, widget.history)) {
      Navigator.pop(context);
      return;
    }
    if (history.marks.isEmpty) {
      // Everything taken off: back to the original (Redo can still bring
      // it back next time).
      Navigator.pop<PhotoEdit>(context, (path: widget.path, history: history));
      return;
    }
    if (identical(history.marks, widget.history.marks)) {
      // Undone and redone back to what was saved: the same copy will do.
      Navigator.pop<PhotoEdit>(context, (
        path: widget.editedPath ?? widget.path,
        history: history,
      ));
      return;
    }
    setState(() => _saving = true);
    try {
      final bytes = await renderEditedPhoto(photo, history.marks);
      final path = await saveEditedPhoto(bytes, originalPath: widget.path);
      if (mounted) {
        Navigator.pop<PhotoEdit>(context, (path: path, history: history));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save the edited photo")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Theme(
      // Media looks best on black, whatever the app theme.
      data: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.dark(
          primary: scheme.primary,
          onPrimary: scheme.onPrimary,
        ),
      ),
      child: PopScope(
        canPop: !_changed && !_saving,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || _saving) return;
          if (_editing != null) {
            _finishText();
            return;
          }
          final navigator = Navigator.of(context);
          if (await _confirmDiscard()) navigator.pop();
        },
        child: CallbackShortcuts(
          bindings: {
            primaryShortcut(LogicalKeyboardKey.keyZ): _undoLast,
            primaryShortcut(LogicalKeyboardKey.keyZ, shift: true): _redoLast,
            primaryShortcut(LogicalKeyboardKey.keyY): _redoLast,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                leading: IconButton(
                  tooltip: 'Cancel',
                  icon: const Icon(Icons.close),
                  onPressed: () => unawaited(Navigator.maybePop(context)),
                ),
                actions: [
                  IconButton(
                    tooltip: 'Undo',
                    icon: const Icon(Icons.undo_rounded),
                    onPressed: !_history.canUndo || _editing != null
                        ? null
                        : _undoLast,
                  ),
                  IconButton(
                    tooltip: 'Redo',
                    icon: const Icon(Icons.redo_rounded),
                    onPressed: !_history.canRedo || _editing != null
                        ? null
                        : _redoLast,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: Spacing.s),
                    child: FilledButton(
                      onPressed: _photo == null || _saving
                          ? null
                          : () => unawaited(_done()),
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Done'),
                    ),
                  ),
                ],
              ),
              body: Column(
                children: [
                  Expanded(child: _buildCanvas()),
                  SafeArea(top: false, child: _buildTools()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCanvas() {
    final photo = _photo;
    if (_loadFailed) {
      return const Center(child: Text("This photo can't be opened"));
    }
    if (photo == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, box) {
        // The largest size with the photo's shape that fits.
        final aspect = photo.width / photo.height;
        var width = box.maxWidth;
        var height = width / aspect;
        if (height > box.maxHeight) {
          height = box.maxHeight;
          width = height * aspect;
        }
        _canvas = Size(width, height);
        final editing = _editing;
        // The mark being typed into shows in the field, not on the photo.
        final shown = switch (editing?.index) {
          final i? => [..._marks]..removeAt(i),
          null => _marks,
        };
        final drawing = _drawing;
        return Stack(
          children: [
            Center(
              child: SizedBox(
                width: width,
                height: height,
                child: ClipRect(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: _onScaleStart,
                    onScaleUpdate: _onScaleUpdate,
                    onScaleEnd: _onScaleEnd,
                    onTapUp: _onTapUp,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: CustomPaint(painter: _PhotoPainter(photo)),
                        ),
                        CustomPaint(
                          painter: _MarksPainter(
                            marks: shown,
                            drawing: drawing == null
                                ? null
                                : _strokeFrom(drawing),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (editing != null)
              Positioned.fill(child: _buildTextEntry(editing, width)),
          ],
        );
      },
    );
  }

  /// The text field over the photo while a text mark is typed.
  Widget _buildTextEntry(_TextEdit edit, double canvasWidth) {
    final scale = switch (edit.index) {
      final i? => (_marks[i] as TextMark).scale,
      null => 1.0,
    };
    // Shown at the size it'll have on the photo, within readable limits.
    final fontSize = (textMarkFontFraction * canvasWidth * scale).clamp(
      20.0,
      48.0,
    );
    final preview = TextMark(
      text: '',
      color: _color,
      center: Offset.zero,
      filled: _filled,
    );
    return GestureDetector(
      // A tap outside the text finishes it.
      behavior: HitTestBehavior.opaque,
      onTap: _finishText,
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: 48,
              maxWidth: canvasWidth * 0.9,
            ),
            child: IntrinsicWidth(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _filled ? _color : null,
                  borderRadius: BorderRadius.circular(fontSize * 0.3),
                ),
                child: TextField(
                  controller: edit.controller,
                  focusNode: edit.focus,
                  autofocus: true,
                  maxLines: null,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.sentences,
                  cursorColor: textMarkStyle(preview, fontSize).color,
                  style: textMarkStyle(preview, fontSize),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: fontSize * 0.3,
                      vertical: fontSize * 0.15,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTools() {
    final texting = _tool == EditorTool.text;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.m,
        Spacing.s,
        Spacing.m,
        Spacing.m,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final c in editorColors)
                  _ColorDot(
                    color: c,
                    selected: c == _color,
                    onTap: () => setState(() => _color = c),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Spacing.s),
          Row(
            children: [
              _ToolButton(
                tooltip: 'Pen',
                icon: Icons.edit_rounded,
                selected: _tool == EditorTool.pen,
                onPressed: _editing != null
                    ? null
                    : () => setState(() => _tool = EditorTool.pen),
              ),
              _ToolButton(
                tooltip: 'Highlighter',
                icon: Icons.border_color_rounded,
                selected: _tool == EditorTool.highlighter,
                onPressed: _editing != null
                    ? null
                    : () => setState(() => _tool = EditorTool.highlighter),
              ),
              _ToolButton(
                tooltip: 'Text',
                icon: Icons.title_rounded,
                selected: texting,
                onPressed: _editing != null
                    ? null
                    : () => _startNewText(const Offset(0.5, 0.5)),
              ),
              const SizedBox(width: Spacing.s),
              Expanded(
                child: texting
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: _ToolButton(
                          tooltip: _filled ? 'Plain text' : 'Text on a box',
                          icon: Icons.format_color_fill_rounded,
                          selected: _filled,
                          onPressed: () => setState(() => _filled = !_filled),
                        ),
                      )
                    : Slider(
                        min: _minPenWidth,
                        max: _maxPenWidth,
                        value: _penWidth,
                        label: 'Size',
                        onChanged: (v) => setState(() => _penWidth = v),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.photo);

  final ui.Image photo;

  @override
  void paint(Canvas canvas, Size size) => paintPhoto(canvas, size, photo);

  @override
  bool shouldRepaint(_PhotoPainter old) => old.photo != photo;
}

class _MarksPainter extends CustomPainter {
  _MarksPainter({required this.marks, this.drawing});

  final List<Mark> marks;

  /// The stroke still being drawn, on top.
  final StrokeMark? drawing;

  @override
  void paint(Canvas canvas, Size size) {
    paintMarks(canvas, size, marks);
    if (drawing case final d?) paintStrokeMark(canvas, size, d);
  }

  // A new painter comes with every change; repainting marks is cheap.
  @override
  bool shouldRepaint(_MarksPainter old) => true;
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: Spacing.s),
    child: Semantics(
      button: true,
      selected: selected,
      label: 'Colour',
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: AnimatedContainer(
          duration: Durations.short3,
          width: selected ? 36 : 30,
          height: selected ? 36 : 30,
          margin: EdgeInsets.all(selected ? 2 : 5),
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? Colors.white : Colors.white54,
              width: selected ? 3 : 1.5,
            ),
          ),
        ),
      ),
    ),
  );
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    isSelected: selected,
    icon: Icon(icon),
    style: IconButton.styleFrom(
      backgroundColor: selected ? Colors.white24 : null,
    ),
    onPressed: onPressed,
  );
}
