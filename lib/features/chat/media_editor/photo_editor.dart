import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/chat/media_editor/crop_box.dart';
import 'package:airchat/features/chat/media_editor/mark_painter.dart';
import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:airchat/features/chat/media_editor/photo_frame.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The result of editing a photo: the file to send, and the edits (marks,
/// crop, turn) with their undo and redo history, to open it again with
/// everything still editable.
///
/// With nothing done [path] is the original photo; with the edits as they
/// were (only undone and redone back) it's the copy the editor was opened
/// with.
typedef PhotoEdit = ({String path, EditHistory history});

/// Opens the photo at [path] (the original) in the photo editor, to crop,
/// turn, draw and write on it before sending, starting from [history] (an earlier
/// edit of it, whose saved copy is [editedPath]). Completes with the
/// result, or null if the user cancelled or changed nothing. The original
/// file is never changed. See docs/features/photo-editor.md.
Future<PhotoEdit?> showPhotoEditor(
  BuildContext context, {
  required String path,
  String? editedPath,
  EditHistory history = const EditHistory(),
}) => Navigator.of(context).push<PhotoEdit>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) =>
        PhotoEditor(path: path, editedPath: editedPath, history: history),
  ),
);

/// What a touch on the photo does. Crop is a mode of its own, not a tool.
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
    this.history = const EditHistory(),
  });

  /// The original photo.
  final String path;

  /// The copy saved by an earlier edit, if any: [history]'s state applied
  /// to [path].
  final String? editedPath;

  /// Edits, undo and redo from an earlier edit, to start with.
  final EditHistory history;

  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<PhotoEditor> {
  ui.Image? _photo;
  bool _loadFailed = false;
  bool _saving = false;

  /// What's been done to the photo, with undo and redo. Each change makes
  /// a new state (marks are never changed in place) and a new history.
  late EditHistory _history = widget.history;

  EditState get _state => _history.state;
  List<Mark> get _marks => _state.marks;

  /// Replaces the marks without an undo step (during a gesture).
  set _marks(List<Mark> marks) =>
      _history = _history.withState(_state.copyWith(marks: marks));

  EditorTool _tool = EditorTool.pen;
  Color _color = editorColors[2];
  double _penWidth = 0.01;
  bool _filled = false;

  /// The size the edited photo is shown at, for turning touches into
  /// places on the photo.
  Size _out = Size.zero;

  /// Crop mode: the crop being set, as fractions of the photo turned
  /// [_draftTurns] times, and the shape it's held to.
  bool _cropping = false;
  Rect _draftRect = EditState.fullCrop;
  int _draftTurns = 0;
  CropAspect _aspect = CropAspect.free;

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

  Size get _photoSize =>
      Size(_photo!.width.toDouble(), _photo!.height.toDouble());

  /// How the photo is shown now: cropped and turned.
  PhotoFrame get _frame => PhotoFrame.of(_photoSize, _state);

  /// The whole photo's size on screen, in which marks are placed.
  Size get _whole => _frame.photoCanvas(_out);

  /// A point on screen, on the whole photo drawn at [_whole] size.
  Offset _onWhole(Offset local) => _frame.toPhoto(local, _out);

  /// A point on screen as fractions of the photo.
  Offset _fraction(Offset local) {
    final p = _onWhole(local);
    final whole = _whole;
    return Offset(p.dx / whole.width, p.dy / whole.height);
  }

  int? _textAt(Offset local) =>
      textMarkAt(_marks, _whole, _onWhole(local), slop: _textSlop);

  /// A change to the marks, as one undo step.
  void _commit(List<Mark> marks) =>
      _history = _history.push(_state.copyWith(marks: marks));

  bool get _busy => _editing != null || _cropping;

  void _undoLast() {
    if (!_history.canUndo || _busy) return;
    setState(() => _history = _history.undone());
  }

  void _redoLast() {
    if (!_history.canRedo || _busy) return;
    setState(() => _history = _history.redone());
  }

  // Crop.

  /// The photo's width/height once turned [turns] times.
  double _pictureRatio(int turns) {
    final size = _photoSize;
    return turns.isOdd ? size.height / size.width : size.width / size.height;
  }

  void _startCrop() {
    _finishText();
    setState(() {
      _cropping = true;
      _draftTurns = _state.quarterTurns;
      _draftRect = turnRect(_state.crop, _draftTurns);
      _aspect = CropAspect.free;
    });
  }

  void _cancelCrop() => setState(() => _cropping = false);

  /// The crop and turn set, as one undo step.
  void _applyCrop() {
    final crop = turnRect(_draftRect, -_draftTurns);
    setState(() {
      _cropping = false;
      if (crop != _state.crop || _draftTurns != _state.quarterTurns) {
        _history = _history.push(
          _state.copyWith(crop: crop, quarterTurns: _draftTurns),
        );
      }
    });
  }

  void _turnLeft() => setState(() {
    _draftTurns = (_draftTurns + 3) % 4;
    _draftRect = turnRectAnticlockwise(_draftRect);
    _aspect = _aspect.turned;
  });

  void _resetCrop() => setState(() {
    _draftTurns = 0;
    _draftRect = EditState.fullCrop;
    _aspect = CropAspect.free;
  });

  void _setAspect(CropAspect aspect) => setState(() {
    _aspect = aspect;
    final picture = _pictureRatio(_draftTurns);
    if (aspect.ratio(picture) case final ratio?) {
      _draftRect = fitCropRatio(_draftRect, ratio, picture);
    }
  });

  // Touches on the photo.

  void _onScaleStart(ScaleStartDetails d) {
    if (_editing != null) return;
    final hit = _textAt(d.localFocalPoint);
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
      // Moved on the photo, which may be turned on screen.
      final moved = _onWhole(d.localFocalPoint) - _onWhole(_gestureStart);
      final whole = _whole;
      setState(() {
        _marks = [..._marks]
          ..[i] = from.copyWith(
            center:
                from.center +
                Offset(moved.dx / whole.width, moved.dy / whole.height),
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
        final moved = _state;
        if (!identical(before, moved.marks)) {
          setState(
            () => _history = _history
                .withState(moved.copyWith(marks: before))
                .push(moved),
          );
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

  // Widths are fractions of the whole photo's width; a cropped photo shows
  // a part of it larger, so new marks are made thinner by as much to look
  // the same size on screen.
  StrokeMark _strokeFrom(List<Offset> points) => StrokeMark(
    points: List.unmodifiable(points),
    color: _color,
    width:
        _frame.relativeWidth *
        (_tool == EditorTool.highlighter
            ? _penWidth * _highlighterFactor
            : _penWidth),
    highlighter: _tool == EditorTool.highlighter,
  );

  void _onTapUp(TapUpDetails d) {
    if (_editing != null) return;
    final hit = _textAt(d.localPosition);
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
            // The same size on screen whatever the crop, and upright
            // whatever the turn.
            scale: _frame.relativeWidth,
            rotation: -_state.quarterTurns * math.pi / 2,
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
          content: const Text('Your changes to this photo will be lost.'),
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
    if (history.state.isOriginal) {
      // Everything taken off: back to the original (Redo can still bring
      // it back next time).
      Navigator.pop<PhotoEdit>(context, (path: widget.path, history: history));
      return;
    }
    if (identical(history.state, widget.history.state)) {
      // Undone and redone back to what was saved: the same copy will do.
      Navigator.pop<PhotoEdit>(context, (
        path: widget.editedPath ?? widget.path,
        history: history,
      ));
      return;
    }
    setState(() => _saving = true);
    try {
      final bytes = await renderEditedPhoto(photo, history.state);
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
        canPop: !_changed && !_saving && !_cropping,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || _saving) return;
          if (_cropping) {
            _cancelCrop();
            return;
          }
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
              appBar: _cropping
                  ? _buildCropBar()
                  : AppBar(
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
                          onPressed: !_history.canUndo || _busy
                              ? null
                              : _undoLast,
                        ),
                        IconButton(
                          tooltip: 'Redo',
                          icon: const Icon(Icons.redo_rounded),
                          onPressed: !_history.canRedo || _busy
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
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Done'),
                          ),
                        ),
                      ],
                    ),
              body: Column(
                children: [
                  Expanded(
                    child: _cropping ? _buildCropCanvas() : _buildCanvas(),
                  ),
                  SafeArea(
                    top: false,
                    child: _cropping ? _buildCropTools() : _buildTools(),
                  ),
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
        final frame = _frame;
        // The largest size with the edited photo's shape that fits.
        final out = _fit(box.biggest, frame.aspectRatio);
        final width = out.width, height = out.height;
        _out = out;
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
                          child: CustomPaint(
                            painter: _PhotoPainter(photo, frame),
                          ),
                        ),
                        CustomPaint(
                          painter: _MarksPainter(
                            frame: frame,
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
              Positioned.fill(
                child: _buildTextEntry(
                  editing,
                  canvasWidth: width,
                  photoWidth: _whole.width,
                ),
              ),
          ],
        );
      },
    );
  }

  /// The largest size of [aspect] (width/height) that fits [box].
  static Size _fit(Size box, double aspect) {
    var width = box.width;
    var height = width / aspect;
    if (height > box.height) {
      height = box.height;
      width = height * aspect;
    }
    return Size(width, height);
  }

  PreferredSizeWidget _buildCropBar() => AppBar(
    backgroundColor: Colors.black,
    leading: IconButton(
      tooltip: 'Cancel crop',
      icon: const Icon(Icons.close),
      onPressed: _cancelCrop,
    ),
    title: const Text('Crop and rotate'),
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: Spacing.s),
        child: FilledButton(onPressed: _applyCrop, child: const Text('Apply')),
      ),
    ],
  );

  /// Crop mode: the whole photo, turned as set, with the crop frame on it.
  Widget _buildCropCanvas() {
    final photo = _photo!;
    final frame = PhotoFrame(_photoSize, quarterTurns: _draftTurns);
    return LayoutBuilder(
      builder: (context, box) {
        // Room around it, so the corner grips can be reached.
        final out = _fit(
          Size(
            math.max(1, box.maxWidth - Spacing.xl * 2),
            math.max(1, box.maxHeight - Spacing.xl * 2),
          ),
          frame.aspectRatio,
        );
        return Center(
          child: SizedBox.fromSize(
            size: out,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _PhotoPainter(photo, frame)),
                CustomPaint(
                  painter: _MarksPainter(frame: frame, marks: _marks),
                ),
                CropBox(
                  rect: _draftRect,
                  ratio: _aspect.ratio(_pictureRatio(_draftTurns)),
                  onChanged: (r) => setState(() => _draftRect = r),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCropTools() => Padding(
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
              for (final a in CropAspect.values)
                Padding(
                  padding: const EdgeInsets.only(right: Spacing.s),
                  child: ChoiceChip(
                    label: Text(a.label),
                    selected: a == _aspect,
                    onSelected: (_) => _setAspect(a),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Spacing.s),
        Row(
          children: [
            IconButton(
              tooltip: 'Rotate left',
              icon: const Icon(Icons.rotate_left_rounded),
              onPressed: _turnLeft,
            ),
            const Spacer(),
            TextButton(onPressed: _resetCrop, child: const Text('Reset')),
          ],
        ),
      ],
    ),
  );

  /// The text field over the photo while a text mark is typed.
  Widget _buildTextEntry(
    _TextEdit edit, {
    required double canvasWidth,
    required double photoWidth,
  }) {
    final scale = switch (edit.index) {
      final i? => (_marks[i] as TextMark).scale,
      null => _frame.relativeWidth,
    };
    // Shown at the size it'll have on the photo, within readable limits.
    final fontSize = (textMarkFontFraction * photoWidth * scale).clamp(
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
                    : () => _startNewText(_state.crop.center),
              ),
              _ToolButton(
                tooltip: 'Crop and rotate',
                icon: Icons.crop_rotate_rounded,
                selected: false,
                onPressed: _editing != null ? null : _startCrop,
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

/// The photo, framed (cropped and turned) to fill the canvas.
class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.photo, this.frame);

  final ui.Image photo;
  final PhotoFrame frame;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    frame.apply(canvas, size);
    paintPhoto(canvas, frame.photoCanvas(size), photo);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhotoPainter old) =>
      old.photo != photo || old.frame != frame;
}

/// The marks, framed like the photo under them.
class _MarksPainter extends CustomPainter {
  _MarksPainter({required this.frame, required this.marks, this.drawing});

  final PhotoFrame frame;
  final List<Mark> marks;

  /// The stroke still being drawn, on top.
  final StrokeMark? drawing;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    frame.apply(canvas, size);
    final whole = frame.photoCanvas(size);
    paintMarks(canvas, whole, marks);
    if (drawing case final d?) paintStrokeMark(canvas, whole, d);
    canvas.restore();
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
