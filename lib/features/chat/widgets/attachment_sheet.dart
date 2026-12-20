import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:airchat/features/chat/widgets/device_gallery.dart';
import 'package:airchat/features/chat/widgets/media_send_preview.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/video_thumbnail.dart';
import 'package:airchat/shared/widgets/anchored_panel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

/// A system picker the sheet hands over to.
enum AttachmentSource { gallery, camera, files, audio }

/// What the attach sheet completes with.
sealed class AttachmentResult {
  const AttachmentResult();
}

/// Open a system picker (or the camera) for [source].
class OpenAttachmentPicker extends AttachmentResult {
  const OpenAttachmentPicker(this.source);

  final AttachmentSource source;
}

/// Send what was picked in the sheet, in [items]' order, with [caption].
class SendAttachments extends AttachmentResult {
  const SendAttachments(this.items, {this.caption = '', this.captions});

  final List<AttachmentItem> items;

  /// Trimmed; empty for none. With [captions] it's sent as a message of its
  /// own (a caption for the photos went into the preview instead).
  final String caption;

  /// Set when the photos and videos went through the send preview: each
  /// one's caption, by path. Edited photos are then edited copies; delete
  /// them once sent (deleteEditedCopies).
  final Map<String, String?>? captions;
}

/// One thing picked in the sheet: a file on disk, text, or an image from
/// the clipboard (saved to a file only when it's sent).
class AttachmentItem {
  const AttachmentItem.file(
    String this.path, {
    required this.size,
    this.assetId,
  }) : text = null,
       imageBytes = null;

  AttachmentItem.text(String this.text)
    : path = null,
      imageBytes = null,
      assetId = null,
      size = text.length;

  AttachmentItem.image(Uint8List this.imageBytes)
    : path = null,
      text = null,
      assetId = null,
      size = imageBytes.length;

  final String? path;
  final String? text;
  final Uint8List? imageBytes;

  /// The photo or video in the phone's gallery this file is, if any.
  final String? assetId;

  /// Bytes, for the total in the send bar.
  final int size;

  /// Identifies the item across tabs: the same file picked in Gallery and
  /// Recent is one pick.
  String get key => assetId != null
      ? 'asset:$assetId'
      : path ?? (text != null ? 'text:$text' : 'image');

  @override
  bool operator ==(Object other) => other is AttachmentItem && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// What's on the clipboard, for the Clipboard tab.
typedef ClipboardReader = Future<List<AttachmentItem>> Function();

/// The sheet's tabs, along the bottom.
enum AttachmentTab {
  gallery('Gallery', Icons.photo_library_outlined),
  files('Files', Icons.description_outlined),
  audio('Audio', Icons.headphones_outlined),
  recent('Recent', Icons.history_rounded),
  clipboard('Clipboard', Icons.content_paste_rounded);

  const AttachmentTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The attach sheet: tabs for Gallery, Files, Audio, Recent (shared in
/// any chat) and Clipboard. Things picked in it, across tabs, are sent from
/// its send bar; "All photos", "Browse" and the camera hand over to the
/// system pickers and the camera. On phones ([deviceGallery]) Gallery shows
/// the phone's own photos and videos. Completes with null if dismissed.
///
/// On phones it is a bottom sheet that can be dragged taller. On desktop
/// ([desktop]) it is a panel above [anchor], the attach button.
///
/// With [recipient], Send becomes Next when photos or videos are picked: the
/// send preview opens over the sheet for captions and the photo editor
/// ([addMore] adds more there), with any other files picked shown there
/// too. Back from the preview returns to the sheet
/// with the picks kept.
Future<AttachmentResult?> showAttachmentSheet(
  BuildContext context, {
  required bool camera,
  bool deviceGallery = false,
  ClipboardReader? readClipboard,
  String? recipient,
  Future<List<String>> Function()? addMore,
  BuildContext? anchor,
  bool? desktop,
}) {
  if ((desktop ?? isDesktop) && anchor != null) {
    return showAnchoredPanel<AttachmentResult>(
      anchor: anchor,
      size: AttachmentSheet.panelSize,
      builder: (context) => AttachmentSheet(
        panel: true,
        camera: camera,
        deviceGallery: deviceGallery,
        readClipboard: readClipboard ?? readClipboardItems,
        recipient: recipient,
        addMore: addMore,
      ),
    );
  }
  return showModalBottomSheet<AttachmentResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // The sheet draws its own handle, inside the part that drags.
    showDragHandle: false,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 1,
      snap: true,
      snapSizes: const [0.62],
      builder: (context, controller) => AttachmentSheet(
        scrollController: controller,
        camera: camera,
        deviceGallery: deviceGallery,
        readClipboard: readClipboard ?? readClipboardItems,
        recipient: recipient,
        addMore: addMore,
      ),
    ),
  );
}

/// Text, and on desktop and iPhone copied files or an image.
Future<List<AttachmentItem>> readClipboardItems() async {
  final items = <AttachmentItem>[];
  if (isDesktop || Platform.isIOS) {
    try {
      final files = sendablePaths(await Pasteboard.files());
      for (final f in files) {
        items.add(AttachmentItem.file(f, size: File(f).lengthSync()));
      }
      if (files.isEmpty) {
        final image = await Pasteboard.image;
        if (image != null && image.isNotEmpty) {
          items.add(AttachmentItem.image(image));
        }
      }
    } catch (e) {
      // Formats the plugin can't read: text only.
      debugPrint('Clipboard: $e');
    }
  }
  final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
  if (text != null && text.isNotEmpty) items.add(AttachmentItem.text(text));
  return items;
}

class AttachmentSheet extends ConsumerStatefulWidget {
  const AttachmentSheet({
    super.key,
    this.scrollController,
    required this.camera,
    required this.readClipboard,
    this.panel = false,
    this.deviceGallery = false,
    this.recipient,
    this.addMore,
  });

  /// The bottom sheet's, so scrolling a tab to its top drags the sheet.
  final ScrollController? scrollController;
  final bool camera;

  /// Shown in a desktop panel, which has its own shape: no drag handle.
  final bool panel;

  /// The most room it takes as a desktop panel.
  static const panelSize = Size(440, 560);
  final bool deviceGallery;
  final ClipboardReader readClipboard;

  /// Who it's for, shown in the send preview; null sends without one.
  final String? recipient;
  final Future<List<String>> Function()? addMore;

  @override
  ConsumerState<AttachmentSheet> createState() => _AttachmentSheetState();
}

class _AttachmentSheetState extends ConsumerState<AttachmentSheet> {
  var _tab = AttachmentTab.gallery;
  final _picked = <AttachmentItem>[];
  final _caption = TextEditingController();
  Future<List<AttachmentItem>>? _clipboard;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _toggle(AttachmentItem item) => setState(() {
    if (!_picked.remove(item)) _picked.add(item);
  });

  /// 1-based place in the send order, or 0 if not picked.
  int _orderOf(AttachmentItem item) => _orderOfKey(item.key);

  int _orderOfKey(String key) => _picked.indexWhere((i) => i.key == key) + 1;

  /// A photo or video from the phone: its file is looked up when it's
  /// picked (on iPhone it may first come down from iCloud).
  Future<void> _toggleAsset(AssetEntity asset) async {
    final key = 'asset:${asset.id}';
    if (_orderOfKey(key) > 0) {
      setState(() => _picked.removeWhere((i) => i.key == key));
      return;
    }
    final file = await asset.originFile;
    if (file == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open that photo")),
        );
      }
      return;
    }
    final size = await file.length();
    if (!mounted || _orderOfKey(key) > 0) return;
    setState(
      () => _picked.add(
        AttachmentItem.file(file.path, size: size, assetId: asset.id),
      ),
    );
  }

  void _open(AttachmentSource source) =>
      Navigator.pop(context, OpenAttachmentPicker(source));

  /// Whether Send opens the send preview first.
  bool get _previewFirst =>
      widget.recipient != null && _picked.any(_isPhotoOrVideo);

  bool _previewing = false;

  Future<void> _send() async {
    final caption = _caption.text.trim();
    if (!_previewFirst) {
      Navigator.pop(
        context,
        SendAttachments(List.of(_picked), caption: caption),
      );
      return;
    }
    if (_previewing) return;
    _previewing = true;
    try {
      await _previewAndSend(caption);
    } finally {
      _previewing = false;
    }
  }

  /// Shows the files picked (photos and videos, and any other files with
  /// them) in the send preview, then completes the sheet with everything
  /// picked: the files as they came back from the preview (some removed,
  /// added or edited), in place of the first one picked; copied text where
  /// it was.
  Future<void> _previewAndSend(String caption) async {
    // A copied image needs a file to be shown and edited.
    final items = [
      for (final i in _picked)
        if (i.imageBytes case final bytes?)
          AttachmentItem.file(await savePastedImage(bytes), size: i.size)
        else
          i,
    ];
    if (!mounted) return;
    // Every file picked shows in the preview (others as an icon, name and
    // size); only copied text stays out.
    final files = [for (final i in items) ?i.path];
    // Only photos and videos: the caption goes on the first, where it can
    // still be changed. Otherwise it stays a message of its own.
    final captionOnMedia = items.every(_isPhotoOrVideo) && caption.isNotEmpty;
    final chosen = await showMediaSendPreview(
      context,
      paths: files,
      recipient: widget.recipient!,
      addMore: widget.addMore,
      captions: {if (captionOnMedia) files.first: caption},
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    final byPath = {for (final i in items) ?i.path: i};
    final previewed = [
      for (final m in chosen)
        byPath[m.path] ??
            AttachmentItem.file(m.path, size: File(m.path).lengthSync()),
    ];
    // The files as they came back, in place of the first one picked;
    // copied text where it was.
    final first = items.indexWhere((i) => i.path != null);
    Navigator.pop(
      context,
      SendAttachments(
        [
          ...items.take(first),
          ...previewed,
          ...items.skip(first).where((i) => i.path == null),
        ],
        caption: captionOnMedia ? '' : caption,
        captions: {for (final m in chosen) m.path: m.caption},
      ),
    );
  }

  void _selectTab(AttachmentTab tab) => setState(() {
    _tab = tab;
    // Read only when asked: Android tells the user each time an app reads
    // the clipboard.
    if (tab == AttachmentTab.clipboard) _clipboard = widget.readClipboard();
  });

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(sharedFilesProvider).value ?? const [];
    final files = _existing(shared);
    final counts = {
      for (final t in AttachmentTab.values)
        t: _picked.where((i) => _tabOf(i, files).contains(t)).length,
    };
    // Rounded at the top like every bottom sheet, with what's inside clipped
    // to it (it fills the sheet and would square the corners off). The
    // desktop panel is rounded and clipped already.
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: widget.panel
          ? null
          : const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(Radii.xl),
              ),
            ),
      clipBehavior: widget.panel ? Clip.none : Clip.antiAlias,
      child: Column(
        children: [
          if (widget.panel)
            const SizedBox(height: Spacing.s)
          else
            const _Handle(),
          _Header(tab: _tab),
          Expanded(child: _content(files)),
          AnimatedSize(
            duration: Durations.short4,
            curve: Easing.standard,
            alignment: Alignment.topCenter,
            child: _picked.isEmpty
                ? const SizedBox(width: double.infinity)
                : _SendBar(
                    count: _picked.length,
                    bytes: _picked.fold(0, (s, i) => s + i.size),
                    caption: _caption,
                    next: _previewFirst,
                    onSend: () => unawaited(_send()),
                  ),
          ),
          _TabBar(selected: _tab, counts: counts, onSelect: _selectTab),
        ],
      ),
    );
  }

  /// Which tabs list [item], for the counts on the tab bar.
  Set<AttachmentTab> _tabOf(AttachmentItem item, List<SharedFileEntry> files) {
    final path = item.path;
    if (item.assetId != null) return {AttachmentTab.gallery};
    if (path == null || !files.any((f) => f.message.filePath == path)) {
      return {AttachmentTab.clipboard};
    }
    return {
      AttachmentTab.recent,
      switch (messageKindForPath(path)) {
        MessageKind.image || MessageKind.video => AttachmentTab.gallery,
        MessageKind.audio => AttachmentTab.audio,
        _ => AttachmentTab.files,
      },
    };
  }

  Widget _content(List<SharedFileEntry> files) {
    List<SharedFileEntry> of(Set<MessageKind> kinds) => [
      for (final f in files)
        if (kinds.contains(f.message.kind)) f,
    ];
    final controller = widget.scrollController;
    return switch (_tab) {
      AttachmentTab.gallery => _GalleryTab(
        controller: controller,
        camera: widget.camera,
        deviceGallery: widget.deviceGallery,
        media: of({MessageKind.image, MessageKind.video}),
        orderOf: (f) => _orderOf(_itemOf(f)),
        onToggle: (f) => _toggle(_itemOf(f)),
        assetOrderOf: (a) => _orderOfKey('asset:${a.id}'),
        onToggleAsset: (a) => unawaited(_toggleAsset(a)),
        onOpen: _open,
      ),
      AttachmentTab.files => _FileList(
        controller: controller,
        browse: ('Browse files on this device', AttachmentSource.files),
        entries: of({MessageKind.file}),
        empty: 'Documents you share in AirChat show here.',
        orderOf: (f) => _orderOf(_itemOf(f)),
        onToggle: (f) => _toggle(_itemOf(f)),
        onOpen: _open,
      ),
      AttachmentTab.audio => _FileList(
        controller: controller,
        browse: ('Browse audio files', AttachmentSource.audio),
        entries: of({MessageKind.audio}),
        empty: 'Music and recordings you share in AirChat show here.',
        orderOf: (f) => _orderOf(_itemOf(f)),
        onToggle: (f) => _toggle(_itemOf(f)),
        onOpen: _open,
      ),
      AttachmentTab.recent => _FileList(
        controller: controller,
        entries: files,
        empty: 'Files you send or receive in any chat show here.',
        orderOf: (f) => _orderOf(_itemOf(f)),
        onToggle: (f) => _toggle(_itemOf(f)),
        onOpen: _open,
      ),
      AttachmentTab.clipboard => _ClipboardTab(
        controller: controller,
        items: _clipboard ?? Future.value(const []),
        orderOf: _orderOf,
        onToggle: _toggle,
      ),
    };
  }

  AttachmentItem _itemOf(SharedFileEntry f) =>
      AttachmentItem.file(f.message.filePath!, size: f.message.fileSize ?? 0);
}

/// One entry per file still on disk; a file forwarded to several chats
/// shows once, at its newest.
List<SharedFileEntry> _existing(List<SharedFileEntry> all) {
  final seen = <String>{};
  return [
    for (final f in all)
      if (seen.add(f.message.filePath!) &&
          File(f.message.filePath!).existsSync())
        f,
  ];
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xs),
    child: Container(
      width: 32,
      height: 4,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outlineVariant,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.tab});

  final AttachmentTab tab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, subtitle) = switch (tab) {
      AttachmentTab.gallery => ('Gallery', 'Photos and videos'),
      AttachmentTab.files => ('Files', 'Documents of any kind'),
      AttachmentTab.audio => ('Audio', 'Music and recordings'),
      AttachmentTab.recent => (
        'Shared recently',
        'Sent or received in any chat',
      ),
      AttachmentTab.clipboard => ('Clipboard', 'What you copied last'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.l,
        Spacing.xs,
        Spacing.l,
        Spacing.m,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(width: Spacing.s),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The camera and "All photos" tiles, then photos and videos shared in
/// AirChat, three to a row.
class _GalleryTab extends StatelessWidget {
  const _GalleryTab({
    required this.controller,
    required this.camera,
    required this.deviceGallery,
    required this.media,
    required this.orderOf,
    required this.onToggle,
    required this.assetOrderOf,
    required this.onToggleAsset,
    required this.onOpen,
  });

  final ScrollController? controller;
  final bool camera;
  final bool deviceGallery;
  final List<SharedFileEntry> media;
  final int Function(SharedFileEntry) orderOf;
  final void Function(SharedFileEntry) onToggle;
  final int Function(AssetEntity) assetOrderOf;
  final void Function(AssetEntity) onToggleAsset;
  final void Function(AttachmentSource) onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final leading = <Widget>[
      if (camera)
        _ActionTile(
          icon: Icons.photo_camera_outlined,
          label: 'Camera',
          background: scheme.inverseSurface,
          foreground: scheme.onInverseSurface,
          onTap: () => onOpen(AttachmentSource.camera),
        ),
      _ActionTile(
        icon: Icons.photo_library_outlined,
        label: 'All photos',
        background: scheme.primaryContainer,
        foreground: scheme.onPrimaryContainer,
        onTap: () => onOpen(AttachmentSource.gallery),
      ),
    ];
    final shared = [
      for (final f in media)
        _MediaTile(entry: f, order: orderOf(f), onTap: () => onToggle(f)),
    ];
    if (deviceGallery) {
      return DeviceGallery(
        controller: controller,
        leading: leading,
        orderOf: assetOrderOf,
        onToggle: onToggleAsset,
        fallback: shared,
      );
    }
    final tiles = [...leading, ...shared];
    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          sliver: SliverGrid.count(
            crossAxisCount: 3,
            mainAxisSpacing: 3,
            crossAxisSpacing: 3,
            children: tiles,
          ),
        ),
        if (media.isEmpty)
          const SliverToBoxAdapter(
            child: _Hint('Photos and videos you share in AirChat show here.'),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: Spacing.s)),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: Radii.smallAll,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: foreground, size: 30),
          const SizedBox(height: Spacing.xs),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: foreground),
          ),
        ],
      ),
    ),
  );
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.entry,
    required this.order,
    required this.onTap,
  });

  final SharedFileEntry entry;
  final int order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final path = entry.message.filePath!;
    final isVideo = entry.message.kind == MessageKind.video;
    return SelectableMediaTile(
      label: '${isVideo ? 'Video' : 'Photo'} ${p.basename(path)}',
      order: order,
      onTap: onTap,
      picture: isVideo
          ? VideoThumbnail(path: path, decodeWidth: 240)
          : Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: 240,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.broken_image_outlined),
            ),
    );
  }
}

/// A list of shared files, optionally after a row that opens a picker.
class _FileList extends StatelessWidget {
  const _FileList({
    required this.controller,
    required this.entries,
    required this.empty,
    required this.orderOf,
    required this.onToggle,
    required this.onOpen,
    this.browse,
  });

  final ScrollController? controller;
  final (String, AttachmentSource)? browse;
  final List<SharedFileEntry> entries;
  final String empty;
  final int Function(SharedFileEntry) orderOf;
  final void Function(SharedFileEntry) onToggle;
  final void Function(AttachmentSource) onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final browse = this.browse;
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(Spacing.s, 0, Spacing.s, Spacing.s),
      children: [
        if (browse != null)
          _Row(
            leading: _IconSquare(
              icon: Icons.folder_open_rounded,
              background: scheme.primaryContainer,
              foreground: scheme.onPrimaryContainer,
            ),
            title: browse.$1,
            subtitle: 'Pick several at once',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => onOpen(browse.$2),
          ),
        if (entries.isEmpty) _Hint(empty),
        for (final f in entries)
          _Row(
            leading: _FileThumb(message: f.message),
            title: f.message.fileName ?? p.basename(f.message.filePath!),
            subtitle: [
              formatBytes(f.message.fileSize ?? 0),
              '${f.message.outgoing ? 'Sent to' : 'From'} '
                  '${f.peer.displayName}',
              formatListTime(f.message.createdAt),
            ].join(' · '),
            trailing: OrderBadge(order: orderOf(f)),
            selected: orderOf(f) > 0,
            onTap: () => onToggle(f),
          ),
      ],
    );
  }
}

class _ClipboardTab extends StatelessWidget {
  const _ClipboardTab({
    required this.controller,
    required this.items,
    required this.orderOf,
    required this.onToggle,
  });

  final ScrollController? controller;
  final Future<List<AttachmentItem>> items;
  final int Function(AttachmentItem) orderOf;
  final void Function(AttachmentItem) onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder(
      future: items,
      builder: (context, snap) {
        final list = snap.data;
        return ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(
            Spacing.s,
            0,
            Spacing.s,
            Spacing.s,
          ),
          children: [
            if (list == null)
              const Padding(
                padding: EdgeInsets.all(Spacing.xl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (list.isEmpty)
              const _Hint(
                'Nothing copied yet. Copy some text, an image or files, '
                'then come back here.',
              )
            else
              for (final item in list)
                _Row(
                  leading: switch (item) {
                    AttachmentItem(:final imageBytes?) => ClipRRect(
                      borderRadius: Radii.mediumAll,
                      child: Image.memory(
                        imageBytes,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        cacheWidth: 144,
                      ),
                    ),
                    AttachmentItem(:final path?) => _IconSquare(
                      icon: fileIconFor(path),
                      background: scheme.secondaryContainer,
                      foreground: scheme.onSecondaryContainer,
                    ),
                    _ => _IconSquare(
                      icon: Icons.notes_rounded,
                      background: scheme.secondaryContainer,
                      foreground: scheme.onSecondaryContainer,
                    ),
                  },
                  title: switch (item) {
                    AttachmentItem(:final text?) => text.replaceAll(
                      RegExp(r'\s+'),
                      ' ',
                    ),
                    AttachmentItem(:final path?) => p.basename(path),
                    _ => 'Copied image',
                  },
                  subtitle: switch (item) {
                    AttachmentItem(text: _?) =>
                      'Copied text · sent as a message',
                    _ => '${formatBytes(item.size)} · original quality',
                  },
                  trailing: OrderBadge(order: orderOf(item)),
                  selected: orderOf(item) > 0,
                  onTap: () => onToggle(item),
                ),
          ],
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
    this.selected = false,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      child: Material(
        color: selected
            ? theme.colorScheme.secondaryContainer
            : Colors.transparent,
        borderRadius: Radii.largeAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.s,
              vertical: Spacing.s,
            ),
            child: Row(
              children: [
                leading,
                const SizedBox(width: Spacing.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Spacing.s),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IconSquare extends StatelessWidget {
  const _IconSquare({
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(color: background, borderRadius: Radii.mediumAll),
    child: Icon(icon, color: foreground),
  );
}

/// A photo or video's picture, else the file's icon.
class _FileThumb extends StatelessWidget {
  const _FileThumb({required this.message});

  final MessageRow message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final path = message.filePath!;
    final picture = switch (message.kind) {
      MessageKind.image => Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 144,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
      ),
      MessageKind.video => VideoThumbnail(
        path: path,
        showDuration: false,
        decodeWidth: 144,
      ),
      _ => null,
    };
    if (picture == null) {
      final audio = message.kind == MessageKind.audio;
      return _IconSquare(
        icon: audio ? Icons.music_note_rounded : fileIconFor(path),
        background: audio
            ? scheme.tertiaryContainer
            : scheme.surfaceContainerHighest,
        foreground: audio
            ? scheme.onTertiaryContainer
            : scheme.onSurfaceVariant,
      );
    }
    return ClipRRect(
      borderRadius: Radii.mediumAll,
      child: SizedBox.square(dimension: 48, child: picture),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.xl,
        vertical: Spacing.xl,
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// How many are picked and their size, a caption, and Send.
class _SendBar extends StatelessWidget {
  const _SendBar({
    required this.count,
    required this.bytes,
    required this.caption,
    required this.onSend,
    this.next = false,
  });

  final int count;
  final int bytes;
  final TextEditingController caption;
  final VoidCallback onSend;

  /// Send opens the send preview: shown as Next.
  final bool next;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall;
    return Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.m,
          Spacing.s,
          Spacing.m,
          Spacing.xs,
        ),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  count == 1 ? '1 item' : '$count items',
                  style: small?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  ' · ${formatBytes(bytes)}',
                  style: small?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const Spacer(),
                // AirChat sends files as they are: nothing is compressed.
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(Radii.full),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Spacing.s,
                      vertical: Spacing.xxs,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: scheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: Spacing.xs),
                        Text(
                          'Original quality',
                          style: small?.copyWith(
                            color: scheme.onSecondaryContainer,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Spacing.s),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: caption,
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 1024,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    decoration: InputDecoration(
                      hintText: 'Add a caption…',
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: scheme.surfaceContainerHigh,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: Spacing.l,
                        vertical: Spacing.m,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Radii.full),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.s),
                Badge(
                  label: Text('$count'),
                  backgroundColor: scheme.surface,
                  textColor: scheme.primary,
                  offset: const Offset(-2, -2),
                  child: IconButton.filled(
                    tooltip: next ? 'Next' : 'Send',
                    iconSize: 22,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: onSend,
                    icon: Icon(
                      next ? Icons.arrow_forward_rounded : Icons.send_rounded,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The tabs, as a pill along the bottom; each shows how many of its items
/// are picked.
class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.selected,
    required this.counts,
    required this.onSelect,
  });

  final AttachmentTab selected;
  final Map<AttachmentTab, int> counts;
  final ValueChanged<AttachmentTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.xl,
          Spacing.xs,
          Spacing.xl,
          Spacing.s,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.l + Spacing.xxs),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.xxs),
            child: Row(
              children: [
                for (final tab in AttachmentTab.values)
                  Expanded(
                    child: _TabButton(
                      tab: tab,
                      selected: tab == selected,
                      count: tab == selected ? 0 : counts[tab] ?? 0,
                      onTap: () => onSelect(tab),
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

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final AttachmentTab tab;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.l),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: Icon(tab.icon, color: color, size: 20),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.xxs),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: color,
                        fontSize: 10,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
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

/// A photo or video (a copied image counts), as opposed to a file or text.
bool _isPhotoOrVideo(AttachmentItem item) {
  if (item.imageBytes != null) return true;
  final path = item.path;
  return path != null &&
      switch (messageKindForPath(path)) {
        MessageKind.image || MessageKind.video => true,
        _ => false,
      };
}
