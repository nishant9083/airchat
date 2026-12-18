import 'dart:io';

import 'package:airchat/data/providers.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/video_thumbnails.dart';
import 'package:airchat/shared/media/viewer/media_item.dart';
import 'package:airchat/shared/media/viewer/video_page.dart';
import 'package:airchat/shared/media/viewer/zoomable_image.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

/// Full-screen photos and videos of a chat, oldest first, swiped through
/// together.
///
/// - The photo grows out of its bubble and flies back on close (Hero).
/// - Drag down (or up) to close: the photo follows the finger and shrinks,
///   and the chat shows through as the background fades.
/// - Tap shows or hides the bars; pinch or double-tap to zoom.
/// - Keys: ←/→ (or Page Up/Down) move, Space plays or pauses a video,
///   Esc closes.
class MediaViewer extends ConsumerStatefulWidget {
  const MediaViewer({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.peerId,
  });

  final List<MediaItem> items;
  final int initialIndex;

  /// The chat, for the sender's name in the title.
  final String? peerId;

  @override
  ConsumerState<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends ConsumerState<MediaViewer>
    with SingleTickerProviderStateMixin {
  /// Past this many pixels (or a quick flick) a drag closes the viewer.
  static const _dismissDistance = 110.0;
  static const _dismissVelocity = 700.0;

  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  bool _zoomed = false;
  bool _chrome = true;
  bool _closing = false;

  /// Fingers on the screen. From the second one it's a pinch: paging is
  /// switched off at once, before the page swipe can claim the movement
  /// (two fingers spreading sideways otherwise read as a swipe).
  int _pointers = 0;
  bool _multiTouch = false;

  void _pointerDown(PointerDownEvent _) {
    _pointers++;
    if (_pointers >= 2 && !_multiTouch) setState(() => _multiTouch = true);
  }

  void _pointerUp(PointerEvent _) {
    _pointers = (_pointers - 1).clamp(0, 10);
    if (_pointers == 0 && _multiTouch) setState(() => _multiTouch = false);
  }

  /// Video pages by index, so Space reaches the one on screen.
  final Map<int, GlobalKey<VideoPageState>> _videoKeys = {};

  /// How far the current page has been dragged towards closing.
  final _drag = ValueNotifier<Offset>(Offset.zero);
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  Animation<Offset>? _settleAnim;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      final anim = _settleAnim;
      if (anim != null) _drag.value = anim.value;
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _settle.dispose();
    _drag.dispose();
    super.dispose();
  }

  MediaItem get _current => widget.items[_index];

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  void _onDragUpdate(Offset delta) {
    if (_zoomed || _closing) return;
    _settle.stop();
    _drag.value += delta;
  }

  void _onDragEnd(Velocity velocity) {
    if (_closing) return;
    final offset = _drag.value;
    if (offset.dy.abs() > _dismissDistance ||
        velocity.pixelsPerSecond.dy.abs() > _dismissVelocity) {
      _close();
      return;
    }
    _settleAnim = Tween(
      begin: offset,
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _settle, curve: Curves.easeOutCubic));
    _settle.forward(from: 0);
  }

  void _go(int delta) {
    final target = (_index + delta).clamp(0, widget.items.length - 1);
    if (target == _index) return;
    _pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.pageDown) {
      _go(1);
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp) {
      _go(-1);
    } else if (key == LogicalKeyboardKey.escape) {
      _close();
    } else if (key == LogicalKeyboardKey.space && _current.video) {
      _videoKeys[_index]?.currentState?.togglePlay();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Warms the image cache for the neighbours, so swiping is instant.
  void _precacheAround(int index) {
    final media = MediaQuery.of(context);
    for (final i in [index - 1, index + 1]) {
      if (i < 0 || i >= widget.items.length || widget.items[i].video) continue;
      precacheImage(
        ResizeImage(FileImage(File(widget.items[i].path)), width: 720),
        context,
        onError: (_, _) {},
      );
      final target = (media.size.longestSide * media.devicePixelRatio * 2)
          .clamp(0, 4096)
          .round();
      precacheImage(
        ResizeImage(
          FileImage(File(widget.items[i].path)),
          width: target,
          height: target,
          policy: ResizeImagePolicy.fit,
        ),
        context,
        onError: (_, _) {},
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheAround(_index);
  }

  Future<void> _openWith() async {
    final result = await OpenFile.open(_current.path);
    if (result.type != ResultType.done && mounted) {
      SnackbarUtil.show(context, message: "Couldn't open: ${result.message}");
    }
  }

  @override
  Widget build(BuildContext context) {
    final peerName = widget.peerId == null
        ? null
        : ref.watch(peerProvider(widget.peerId!)).value?.displayName;
    return Material(
      type: MaterialType.transparency,
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: ValueListenableBuilder<Offset>(
          valueListenable: _drag,
          builder: (context, drag, _) {
            final progress = (drag.dy.abs() / 400).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: Colors.black.withValues(alpha: 1 - progress)),
                Listener(
                  onPointerDown: _pointerDown,
                  onPointerUp: _pointerUp,
                  onPointerCancel: _pointerUp,
                  child: PageView.builder(
                    controller: _pages,
                    physics: _zoomed || _multiTouch || drag != Offset.zero
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),
                    itemCount: widget.items.length,
                    onPageChanged: (i) {
                      setState(() {
                        _index = i;
                        _zoomed = false;
                      });
                      _precacheAround(i);
                    },
                    itemBuilder: (context, i) {
                      final item = widget.items[i];
                      final current = i == _index;
                      Widget page = item.video
                          ? VideoPage(
                              key: _videoKeys.putIfAbsent(i, GlobalKey.new),
                              path: item.path,
                              active: current,
                              showControls: _chrome,
                              onTap: () => setState(() => _chrome = !_chrome),
                              onDragUpdate: _onDragUpdate,
                              onDragEnd: _onDragEnd,
                            )
                          : ZoomableImage(
                              path: item.path,
                              onTap: () => setState(() => _chrome = !_chrome),
                              onZoomChanged: (z) => setState(() => _zoomed = z),
                              onDragUpdate: _onDragUpdate,
                              onDragEnd: _onDragEnd,
                            );
                      page = Hero(
                        tag: item.heroTag,
                        // A still, never the page itself: a second copy of a
                        // video page would start a second player in flight.
                        flightShuttleBuilder: (_, _, _, _, _) =>
                            _Still(item: item),
                        child: page,
                      );
                      if (!current) return page;
                      return Transform.translate(
                        offset: drag,
                        child: Transform.scale(
                          scale: 1 - progress * 0.3,
                          child: page,
                        ),
                      );
                    },
                  ),
                ),
                if (_current.caption case final caption?)
                  _CaptionBar(
                    caption: caption,
                    visible: _chrome && drag == Offset.zero,
                    // Above a video's own controls.
                    lift: _current.video ? 96 : 0,
                  ),
                _TopBar(
                  visible: _chrome && drag == Offset.zero,
                  title: _current.outgoing ? 'You' : (peerName ?? 'Photo'),
                  subtitle: _current.sentAt == null
                      ? null
                      : '${formatDaySeparator(_current.sentAt!)}, '
                            '${formatClock(_current.sentAt!)}',
                  counter: widget.items.length > 1
                      ? '${_index + 1} of ${widget.items.length}'
                      : null,
                  onClose: _close,
                  onOpenWith: _openWith,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The caption at the bottom, hidden with the bars.
class _CaptionBar extends StatelessWidget {
  const _CaptionBar({
    required this.caption,
    required this.visible,
    required this.lift,
  });

  final String caption;
  final bool visible;
  final double lift;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: lift,
    child: IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Color(0x99000000), Color(0x00000000)],
            ),
          ),
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                child: Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What flies between the bubble and the viewer: the picture only.
class _Still extends ConsumerWidget {
  const _Still({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!item.video) {
      return Image(
        image: ResizeImage(FileImage(File(item.path)), width: 720),
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    final thumb = ref.watch(videoThumbProvider(item.path)).value;
    return thumb == null
        ? const ColoredBox(color: Colors.black)
        : Image.file(thumb.image, fit: BoxFit.contain, gaplessPlayback: true);
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.visible,
    required this.title,
    required this.onClose,
    required this.onOpenWith,
    this.subtitle,
    this.counter,
  });

  final bool visible;
  final String title;
  final String? subtitle;
  final String? counter;
  final VoidCallback onClose;
  final VoidCallback onOpenWith;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x99000000), Color(0x00000000)],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      color: Colors.white,
                      icon: const BackButtonIcon(),
                      onPressed: onClose,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: text.bodySmall?.copyWith(
                                color: Colors.white70,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (counter != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          counter!,
                          style: text.labelLarge?.copyWith(color: Colors.white),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Open with another app',
                      color: Colors.white,
                      icon: const Icon(Icons.open_in_new_rounded),
                      onPressed: onOpenWith,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
