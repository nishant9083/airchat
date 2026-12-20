import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/chat_service.dart' show maxCaptionLength;
import 'package:airchat/features/chat/media_editor/marks.dart';
import 'package:airchat/features/chat/media_editor/photo_editor.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart'
    show fileIconFor;
import 'package:airchat/shared/format/message_format.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// One item to send, with its caption (null for none; files never have
/// one).
typedef MediaToSend = ({String path, String? caption});

/// Shows [paths] (photos and videos; other files show as an icon with
/// their name and size) full screen before sending them to
/// [recipient], like other messengers: swipe through them, remove some,
/// add more, draw and write on photos, give each a caption, then send.
/// Completes with what to send, in order, or null if cancelled.
///
/// A photo that was edited comes back as the path of an edited copy (see
/// docs/features/photo-editor.md). Once sent, pass the paths to
/// [deleteEditedCopies]; if the preview is cancelled it deletes them itself.
///
/// [addMore] picks more to add (the gallery); left out, there's no add
/// button. [captions] are captions to start with, by path.
Future<List<MediaToSend>?> showMediaSendPreview(
  BuildContext context, {
  required List<String> paths,
  required String recipient,
  Future<List<String>> Function()? addMore,
  Map<String, String> captions = const {},
}) => Navigator.of(context).push<List<MediaToSend>>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => MediaSendPreview(
      paths: paths,
      recipient: recipient,
      addMore: addMore,
      captions: captions,
    ),
  ),
);

class MediaSendPreview extends StatefulWidget {
  const MediaSendPreview({
    super.key,
    required this.paths,
    required this.recipient,
    this.addMore,
    this.captions = const {},
  });

  final List<String> paths;
  final String recipient;
  final Future<List<String>> Function()? addMore;
  final Map<String, String> captions;

  @override
  State<MediaSendPreview> createState() => _MediaSendPreviewState();
}

class _MediaSendPreviewState extends State<MediaSendPreview> {
  late final List<String> _paths = [...widget.paths];
  final _pages = PageController();
  int _index = 0;

  /// Captions typed so far, by path; the field shows the current item's.
  late final _captions = <String, String>{...widget.captions};
  late final _caption = FormattingTextController(
    text: _captions[_paths.first] ?? '',
  );

  /// Edited photos: the original of each edited copy in [_paths], and the
  /// edits (marks, crop, turn) with their undo and redo by original, so editing again picks up
  /// where Done left off. Kept until the preview is sent or cancelled.
  final _originals = <String, String>{};
  final _histories = <String, EditHistory>{};

  /// Whether Send was pressed: the edited copies are then the caller's.
  bool _sent = false;

  @override
  void dispose() {
    _pages.dispose();
    _caption.dispose();
    if (!_sent) unawaited(deleteEditedCopies(_originals.keys));
    super.dispose();
  }

  /// Makes item [i] current, showing its caption in the field.
  void _select(int i) {
    _index = i;
    _caption.text = _captions[_paths[i]] ?? '';
  }

  void _send() {
    _sent = true;
    Navigator.pop(context, [
      for (final path in _paths)
        (
          path: path,
          caption: switch (_captions[path]?.trim()) {
            final c? when c.isNotEmpty && _isMedia(path) => c,
            _ => null,
          },
        ),
    ]);
  }

  /// Opens the current photo in the photo editor; the result replaces it,
  /// keeping its caption.
  Future<void> _edit() async {
    final current = _paths[_index];
    final original = _originals[current] ?? current;
    final edit = await showPhotoEditor(
      context,
      path: original,
      editedPath: current == original ? null : current,
      history: _histories[original] ?? const EditHistory(),
    );
    if (edit == null || !mounted) return;
    final i = _paths.indexOf(current);
    if (i < 0) return;
    setState(() {
      if (edit.history.isEmpty) {
        _histories.remove(original);
      } else {
        _histories[original] = edit.history;
      }
    });
    // Only the history changed (undone and redone back): same file.
    if (edit.path == current) return;
    // The copy from an earlier edit is replaced.
    if (current != original) unawaited(deleteEditedCopies([current]));
    setState(() {
      _originals.remove(current);
      if (edit.path != original) _originals[edit.path] = original;
      _paths[i] = edit.path;
      if (_captions.remove(current) case final caption?) {
        _captions[edit.path] = caption;
      }
    });
  }

  void _show(int i) {
    setState(() => _select(i));
    if (_pages.hasClients) {
      unawaited(
        _pages.animateToPage(
          i,
          duration: Durations.medium2,
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _removeCurrent() {
    if (_paths.length == 1) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      final removed = _paths.removeAt(_index);
      _captions.remove(removed);
      final original = _originals.remove(removed);
      _histories.remove(original ?? removed);
      if (original != null) unawaited(deleteEditedCopies([removed]));
      _select(_index >= _paths.length ? _paths.length - 1 : _index);
    });
    _pages.jumpToPage(_index);
  }

  Future<void> _addMore() async {
    final more = await widget.addMore!();
    if (!mounted || more.isEmpty) return;
    final fresh = [
      for (final m in more)
        if (!_paths.contains(m) && !_originals.containsValue(m)) m,
    ];
    if (fresh.isEmpty) return;
    setState(() => _paths.addAll(fresh));
    _show(_paths.length - fresh.length);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = _paths.length;
    return Theme(
      // Media looks best on black, whatever the app theme.
      data: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.dark(
          primary: scheme.primary,
          onPrimary: scheme.onPrimary,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          leading: IconButton(
            tooltip: 'Cancel',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Send to ${widget.recipient}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                count == 1 ? '1 item' : '${_index + 1} of $count',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            if (_isEditable(_paths[_index]))
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => unawaited(_edit()),
              ),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.delete_outline),
              onPressed: _removeCurrent,
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: count,
                onPageChanged: (i) => setState(() => _select(i)),
                itemBuilder: (_, i) => _Large(path: _paths[i]),
              ),
            ),
            if (!_isMedia(_paths[_index]))
              // Captions show only under photos and videos.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Spacing.m,
                  Spacing.m,
                  Spacing.m,
                  0,
                ),
                child: Text(
                  'Files are sent without a caption',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: Colors.white70),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Spacing.m,
                  Spacing.s,
                  Spacing.m,
                  0,
                ),
                child: TextField(
                  controller: _caption,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: maxCaptionLength,
                  // The counter only shows near the limit.
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => currentLength > maxCaptionLength - 100
                      ? Text('$currentLength / $maxLength')
                      : null,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'Add a caption…',
                    filled: true,
                    fillColor: Colors.white12,
                    border: const OutlineInputBorder(
                      borderRadius: Radii.largeAll,
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: Spacing.l,
                      vertical: Spacing.m,
                    ),
                    prefixIcon: const Icon(Icons.short_text_rounded),
                  ),
                  onChanged: (text) => _captions[_paths[_index]] = text,
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(Spacing.m),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 56,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final (i, path) in _paths.indexed)
                              Padding(
                                padding: const EdgeInsets.only(
                                  right: Spacing.s,
                                ),
                                child: _Thumb(
                                  key: ValueKey(path),
                                  path: path,
                                  selected: i == _index,
                                  onTap: () => _show(i),
                                ),
                              ),
                            if (widget.addMore != null)
                              _AddMore(onTap: () => unawaited(_addMore())),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: Spacing.m),
                    Badge(
                      label: Text('$count'),
                      isLabelVisible: count > 1,
                      child: IconButton.filled(
                        tooltip: count == 1 ? 'Send' : 'Send $count',
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(56),
                        ),
                        icon: const Icon(Icons.send_rounded),
                        onPressed: _send,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _isVideo(String path) => fileKindFromPath(path) == FileKind.video;

/// A photo or video, shown as itself; anything else shows as a file.
bool _isMedia(String path) => switch (fileKindFromPath(path)) {
  FileKind.image || FileKind.video => true,
  _ => false,
};

/// The size of the file at [path], or null if it can't be read.
int? _sizeOf(String path) {
  try {
    return File(path).lengthSync();
  } on FileSystemException {
    return null;
  }
}

/// Photos can be drawn on; GIFs can't (only their first frame would be
/// kept), nor videos.
bool _isEditable(String path) =>
    fileKindFromPath(path) == FileKind.image &&
    p.extension(path).toLowerCase() != '.gif';

/// One item, as large as fits.
class _Large extends StatelessWidget {
  const _Large({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    if (!_isMedia(path)) return _FileCard(path: path);
    if (_isVideo(path)) {
      return Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoThumbnail(path: path, decodeWidth: 720),
              const Center(
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.black54,
                  child: Icon(Icons.videocam_rounded, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return InteractiveViewer(
      maxScale: 4,
      child: Center(
        child: Image.file(
          File(path),
          fit: BoxFit.contain,
          cacheWidth: 1440,
          errorBuilder: (_, _, _) => const Icon(
            Icons.broken_image_outlined,
            color: Colors.white54,
            size: 64,
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    super.key,
    required this.path,
    required this.selected,
    required this.onTap,
  });

  final String path;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final video = _isVideo(path);
    final file = !_isMedia(path);
    return Semantics(
      button: true,
      selected: selected,
      label: file
          ? 'File ${p.basename(path)}'
          : video
          ? 'Video'
          : 'Photo',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Durations.short3,
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            borderRadius: Radii.smallAll,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(Radii.s - 2)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (file)
                  ColoredBox(
                    color: Colors.white12,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(fileIconFor(path), size: 22),
                        Text(
                          _extensionLabel(path),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (video)
                  VideoThumbnail(
                    path: path,
                    showDuration: false,
                    decodeWidth: 120,
                  )
                else
                  Image.file(
                    File(path),
                    fit: BoxFit.cover,
                    cacheWidth: 120,
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: Colors.white12,
                      child: Icon(Icons.broken_image_outlined, size: 20),
                    ),
                  ),
                if (video)
                  const Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.videocam_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddMore extends StatelessWidget {
  const _AddMore({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Add more',
    child: Material(
      color: Colors.white12,
      borderRadius: Radii.smallAll,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.smallAll,
        child: const SizedBox.square(
          dimension: 56,
          child: Icon(Icons.add_photo_alternate_outlined),
        ),
      ),
    ),
  );
}

/// "PDF", "ZIP"… for [path]; "FILE" without an extension.
String _extensionLabel(String path) {
  final ext = p.extension(path).replaceFirst('.', '').toUpperCase();
  return ext.isEmpty ? 'FILE' : ext;
}

/// A file that isn't a photo or video: its icon, name, type and size.
class _FileCard extends StatelessWidget {
  const _FileCard({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final size = _sizeOf(path);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 112,
              height: 112,
              decoration: const BoxDecoration(
                color: Colors.white12,
                borderRadius: Radii.extraLargeAll,
              ),
              child: Icon(fileIconFor(path), size: 56, color: Colors.white),
            ),
            const SizedBox(height: Spacing.l),
            Text(
              p.basename(path),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: text.titleMedium?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: Spacing.xs),
            Text(
              [
                _extensionLabel(path),
                size == null ? "Can't be read" : formatBytes(size),
              ].join(' · '),
              style: text.bodyMedium?.copyWith(color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}
