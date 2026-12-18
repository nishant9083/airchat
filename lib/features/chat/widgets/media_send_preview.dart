import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/chat_service.dart' show maxCaptionLength;
import 'package:airchat/shared/format/message_format.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:material_ui/material_ui.dart';

/// One photo or video to send, with its caption (null for none).
typedef MediaToSend = ({String path, String? caption});

/// Shows [paths] (photos and videos) full screen before sending them to
/// [recipient], like other messengers: swipe through them, remove some,
/// add more, give each a caption, then send. Completes with what to send,
/// in order, or null if cancelled.
///
/// [addMore] picks more to add (the gallery); left out, there's no add
/// button.
Future<List<MediaToSend>?> showMediaSendPreview(
  BuildContext context, {
  required List<String> paths,
  required String recipient,
  Future<List<String>> Function()? addMore,
}) => Navigator.of(context).push<List<MediaToSend>>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) =>
        MediaSendPreview(paths: paths, recipient: recipient, addMore: addMore),
  ),
);

class MediaSendPreview extends StatefulWidget {
  const MediaSendPreview({
    super.key,
    required this.paths,
    required this.recipient,
    this.addMore,
  });

  final List<String> paths;
  final String recipient;
  final Future<List<String>> Function()? addMore;

  @override
  State<MediaSendPreview> createState() => _MediaSendPreviewState();
}

class _MediaSendPreviewState extends State<MediaSendPreview> {
  late final List<String> _paths = [...widget.paths];
  final _pages = PageController();
  int _index = 0;

  /// Captions typed so far, by path; the field shows the current item's.
  final _captions = <String, String>{};
  final _caption = FormattingTextController();

  @override
  void dispose() {
    _pages.dispose();
    _caption.dispose();
    super.dispose();
  }

  /// Makes item [i] current, showing its caption in the field.
  void _select(int i) {
    _index = i;
    _caption.text = _captions[_paths[i]] ?? '';
  }

  void _send() => Navigator.pop(context, [
    for (final path in _paths)
      (
        path: path,
        caption: switch (_captions[path]?.trim()) {
          final c? when c.isNotEmpty => c,
          _ => null,
        },
      ),
  ]);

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
      _captions.remove(_paths.removeAt(_index));
      _select(_index >= _paths.length ? _paths.length - 1 : _index);
    });
    _pages.jumpToPage(_index);
  }

  Future<void> _addMore() async {
    final more = await widget.addMore!();
    if (!mounted || more.isEmpty) return;
    final fresh = [
      for (final m in more)
        if (!_paths.contains(m)) m,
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

/// One item, as large as fits.
class _Large extends StatelessWidget {
  const _Large({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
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
    return Semantics(
      button: true,
      selected: selected,
      label: video ? 'Video' : 'Photo',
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
                if (video)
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
