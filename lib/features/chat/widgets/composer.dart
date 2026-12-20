import 'dart:async';
import 'dart:io';

import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/camera/camera_page.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:airchat/features/chat/media_selection.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:airchat/features/chat/typing.dart';
import 'package:airchat/features/chat/widgets/attachment_sheet.dart';
import 'package:airchat/features/chat/widgets/audio_recorder.dart';
import 'package:airchat/features/chat/widgets/composer_button.dart';
import 'package:airchat/features/chat/widgets/media_send_preview.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/emoji/emoji_panel.dart';
import 'package:airchat/shared/format/message_format.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;

/// The bar at the bottom of a chat: emoji, the text field, attachments,
/// and send or record.
///
/// The mic records a voice note right in the bar: while recording, the
/// field gives way to the time recorded with Discard and Pause, and the
/// round button sends. On desktop Esc discards and Enter sends.
///
/// The emoji button opens the emoji panel under the field. On phones it
/// takes the keyboard's place (tapping the field or Back brings the keyboard
/// back); on desktop it opens beside the keyboard and Esc closes it.
///
/// Messages can be written and sent offline; they wait in the outbox. On
/// desktop, Enter sends and Shift+Enter starts a new line, and Esc cancels a
/// reply or edit.
class Composer extends ConsumerStatefulWidget {
  const Composer({
    super.key,
    required this.peerId,
    this.onSent,
    this.replyTo,
    this.editing,
    this.onCancel,
  });

  final String peerId;

  /// Called after something was sent, so the chat can scroll to it.
  final VoidCallback? onSent;

  /// The message being answered: shown above the field and sent with the
  /// text.
  final MessageRow? replyTo;

  /// One of this user's text messages being edited: its text fills the
  /// field and sending saves the change.
  final MessageRow? editing;

  /// Ends replying or editing.
  final VoidCallback? onCancel;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer> {
  // Shows *bold*, _italic_ and the rest while typing.
  final _controller = FormattingTextController();
  final _focus = FocusNode();
  // The connection is kept from the start: leaving the chat while typing
  // sends a last "stopped typing" from dispose, when ref can't be used.
  late final ConnectionService _connection;
  late final _typing = TypingSender(
    send: (typing) => sendTyping(_connection, widget.peerId, typing),
  );

  static bool get _isDesktop => isDesktop;
  static bool get _hasCamera => Platform.isAndroid || Platform.isIOS;

  /// The emoji panel is showing.
  bool _emojiOpen = false;

  /// A voice note being recorded; the bar shows it while it is.
  late final _voice = newVoiceRecorder()..addListener(_onVoice);

  void _onVoice() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _connection = ref.read(connectionServiceProvider);
    // On phones the panel stands in for the keyboard: the keyboard coming
    // back (the field focused) closes it.
    _focus.addListener(() {
      if (_focus.hasFocus && _emojiOpen && !_isDesktop) {
        setState(() => _emojiOpen = false);
      }
    });
    _controller.addListener(() {
      setState(() {});
      // Editing an old message isn't "typing" a new one.
      if (widget.editing == null) _typing.onTextChanged(_controller.text);
    });
  }

  @override
  void didUpdateWidget(Composer old) {
    super.didUpdateWidget(old);
    final editing = widget.editing;
    if (editing != null && editing.id != old.editing?.id) {
      _controller.text = editing.body;
      _controller.selection = TextSelection.collapsed(
        offset: editing.body.length,
      );
      _focus.requestFocus();
    } else if (editing == null && old.editing != null) {
      _controller.clear();
    }
    if (widget.replyTo != null && widget.replyTo?.id != old.replyTo?.id) {
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _voice
      ..removeListener(_onVoice)
      ..dispose();
    _typing.stop();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _snack(String message) {
    if (mounted) SnackbarUtil.show(context, message: message);
  }

  Future<void> _sendText() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final editing = widget.editing;
    final replyTo = widget.replyTo;
    _controller.clear();
    widget.onCancel?.call();
    final chat = ref.read(chatServiceProvider);
    try {
      if (editing != null) {
        if (text != editing.body) {
          await chat.editMessage(widget.peerId, editing.id, text);
        }
        return;
      }
      widget.onSent?.call();
      await chat.sendText(widget.peerId, text, replyTo: replyTo?.id);
    } catch (e) {
      _snack('Could not send the message: $e');
    }
  }

  /// The mic: starts recording in the bar.
  Future<void> _startVoice() async {
    setState(() => _emojiOpen = false);
    try {
      await _voice.start();
    } catch (e) {
      log('Failed to start recording: $e');
      _snack('Could not start recording');
    }
  }

  /// Send while recording: stops and sends what was recorded.
  Future<void> _finishVoice() async {
    try {
      final path = await _voice.finish();
      if (path != null) await _sendVoiceNote(path, p.basename(path));
    } catch (e) {
      log('Failed to stop recording: $e');
      _snack('Could not stop recording');
    }
  }

  Future<void> _discardVoice() async {
    try {
      await _voice.discard();
    } catch (e) {
      log('Failed to discard recording: $e');
    }
  }

  Future<void> _sendVoiceNote(String path, String name) async {
    widget.onSent?.call();
    try {
      await ref
          .read(chatServiceProvider)
          .sendAttachment(
            widget.peerId,
            sourcePath: path,
            name: name,
            kind: MessageKind.audio,
            copy: false,
          );
    } catch (e) {
      _snack('Could not send the voice note: $e');
    }
  }

  /// Ctrl/Cmd+V: copied files or an image are sent (after a confirmation);
  /// anything else pastes as text.
  Future<void> _paste() async {
    try {
      final files = await Pasteboard.files();
      if (files.isNotEmpty) return await _confirmAndSend(files);
      final image = await Pasteboard.image;
      if (image != null && image.isNotEmpty) {
        return await _confirmAndSend([await savePastedImage(image)]);
      }
    } catch (e) {
      // Clipboard formats the plugin can't read: fall back to text.
      debugPrint('Paste: $e');
    }
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    final value = _controller.value;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    _controller.value = value.copyWith(
      text: value.text.replaceRange(sel.start, sel.end, text),
      selection: TextSelection.collapsed(offset: sel.start + text.length),
      composing: TextRange.empty,
    );
  }

  /// Lists [paths] to confirm (drops and pastes are easy to do by
  /// accident), then sends them.
  Future<void> _confirmAndSend(List<String> paths) async {
    if (!mounted) return;
    final name = _recipient;
    try {
      await sendFilesWithConfirm(
        context,
        ref.read(chatServiceProvider),
        peerId: widget.peerId,
        name: name,
        paths: paths,
      );
      widget.onSent?.call();
    } catch (e) {
      _snack('Could not send: $e');
    }
  }

  /// A GIF or sticker from the keyboard's GIF or sticker panel (Android
  /// keyboards such as Gboard). Sent at once, like other messengers do; the keyboard
  /// found it online, AirChat only receives the file.
  Future<void> _insertFromKeyboard(KeyboardInsertedContent content) async {
    final bytes = content.data;
    final ext = keyboardImageTypes[content.mimeType.toLowerCase()];
    if (bytes == null || bytes.isEmpty || ext == null) {
      _snack("Couldn't read that from the keyboard");
      return;
    }
    // GIFs are photos that play; PNG and WebP from a keyboard are stickers
    // (shown without a bubble); a JPEG is just a photo.
    final kind = switch (ext) {
      'png' || 'webp' => MessageKind.sticker,
      _ => MessageKind.image,
    };
    try {
      final path = await saveImageBytes(
        bytes,
        label: switch (ext) {
          'gif' => 'GIF',
          'jpg' => 'Photo',
          _ => 'Sticker',
        },
        extension: ext,
      );
      widget.onSent?.call();
      await ref
          .read(chatServiceProvider)
          .sendAttachment(
            widget.peerId,
            sourcePath: path,
            name: p.basename(path),
            kind: kind,
          );
    } catch (e) {
      _snack('Could not send: $e');
    }
  }

  void _toggleEmoji() {
    if (_emojiOpen) {
      setState(() => _emojiOpen = false);
      _focus.requestFocus();
      return;
    }
    if (!_isDesktop) _focus.unfocus();
    setState(() => _emojiOpen = true);
  }

  String get _recipient =>
      ref.read(peerProvider(widget.peerId)).value?.displayName ?? 'this chat';

  /// Runs a picker, telling the user if it fails (no permission, no
  /// camera, a file that can't be read).
  Future<void> _guard(String action, Future<void> Function() body) async {
    try {
      await body();
    } catch (e, st) {
      log('Failed to $action: $e\n$st');
      _snack('Could not $action');
    }
  }

  /// The attach button: the attach sheet (on desktop a panel above
  /// [anchor], the button), then what it asked for: send what was picked in
  /// it, or open the gallery, camera or a file picker.
  Future<void> _attach(BuildContext anchor) async {
    final result = await showAttachmentSheet(
      context,
      anchor: anchor,
      camera: _hasCamera,
      deviceGallery: _hasCamera,
      recipient: _recipient,
      addMore: pickGalleryMedia,
    );
    if (result == null || !mounted) return;
    switch (result) {
      case SendAttachments(:final items, :final caption, :final captions):
        await _guard('send', () => _sendPicked(items, caption, captions));
      case OpenAttachmentPicker(source: AttachmentSource.gallery):
        await _guard(
          'open the gallery',
          () async => _previewAndSend(await pickGalleryMedia()),
        );
      case OpenAttachmentPicker(source: AttachmentSource.camera):
        await _capture();
      case OpenAttachmentPicker(source: AttachmentSource.files):
        await _pickAndConfirm(audio: false);
      case OpenAttachmentPicker(source: AttachmentSource.audio):
        await _pickAndConfirm(audio: true);
    }
  }

  /// Sends what was picked in the attach sheet, in the order picked: files
  /// as they are, copied text as a message. Photos and videos that went
  /// through the send preview carry their [captions] from it. Otherwise a
  /// caption goes with a single photo or video, or follows as a message of
  /// its own.
  Future<void> _sendPicked(
    List<AttachmentItem> items,
    String caption,
    Map<String, String?>? captions,
  ) async {
    final chat = ref.read(chatServiceProvider);
    final paths = [for (final i in items) ?i.path];
    final captionOnFile =
        captions == null &&
        caption.isNotEmpty &&
        items.length == 1 &&
        paths.length == 1 &&
        switch (messageKindForPath(paths.single)) {
          MessageKind.image || MessageKind.video => true,
          _ => false,
        };
    widget.onSent?.call();
    for (final item in items) {
      if (item.text case final text?) {
        await chat.sendText(widget.peerId, text);
        continue;
      }
      final path = item.path ?? await savePastedImage(item.imageBytes!);
      await sendFiles(
        chat,
        widget.peerId,
        [path],
        captions: {
          if (captionOnFile)
            path: caption
          else if (captions != null)
            path: captions[path],
        },
      );
    }
    if (caption.isNotEmpty && !captionOnFile) {
      await chat.sendText(widget.peerId, caption);
    }
    // Sent copies are in the Sent folder now.
    await deleteEditedCopies(paths);
  }

  /// The camera: tap for a photo, hold for a video; then the preview.
  Future<void> _capture() => _guard('open the camera', () async {
    final shot = await openCamera(context);
    if (shot != null) await _previewAndSend([shot.path]);
  });

  /// Photos and videos: shown full screen first, where some can be removed
  /// or more added; then sent, showing as an album.
  Future<void> _previewAndSend(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;
    final chosen = await showMediaSendPreview(
      context,
      paths: paths,
      recipient: _recipient,
      addMore: pickGalleryMedia,
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    widget.onSent?.call();
    final sent = [for (final m in chosen) m.path];
    try {
      await sendFiles(
        ref.read(chatServiceProvider),
        widget.peerId,
        sent,
        captions: {for (final m in chosen) m.path: m.caption},
      );
    } finally {
      await deleteEditedCopies(sent);
    }
  }

  /// Documents and audio: listed with their sizes to confirm, then sent.
  Future<void> _pickAndConfirm({required bool audio}) =>
      _guard('pick files', () async {
        final paths = await pickFiles(
          audio: audio,
          unreadable: (n) => _snack(
            n == 1
                ? "1 file couldn't be read from its location"
                : "$n files couldn't be read from their location",
          ),
        );
        if (paths.isNotEmpty) await _confirmAndSend(paths);
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasText = _controller.text.trim().isNotEmpty;
    final textStyle = theme.textTheme.bodyLarge?.copyWith(
      color: scheme.onSurface,
      height: 1.5,
    );

    // The text itself, on the pill below: no border or fill of its own.
    // 24 high per line plus 12 above and below: one line is exactly as
    // tall as the icons beside it and the send button.
    Widget field = TextField(
      controller: _controller,
      focusNode: _focus,
      minLines: 1,
      maxLines: 6,
      style: textStyle,
      textCapitalization: TextCapitalization.sentences,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      // Select text for Bold, Italic, Strikethrough and Monospace, as in
      // WhatsApp.
      contextMenuBuilder: (context, state) =>
          AdaptiveTextSelectionToolbar.buttonItems(
            anchors: state.contextMenuAnchors,
            buttonItems: [
              ...state.contextMenuButtonItems,
              if (!state.textEditingValue.selection.isCollapsed)
                for (final (label, marker) in formatActions)
                  ContextMenuButtonItem(
                    label: label,
                    onPressed: () {
                      toggleFormat(_controller, marker);
                      state.hideToolbar();
                    },
                  ),
            ],
          ),
      contentInsertionConfiguration: ContentInsertionConfiguration(
        allowedMimeTypes: keyboardImageTypes.keys.toList(),
        onContentInserted: (content) => unawaited(_insertFromKeyboard(content)),
      ),
      decoration: InputDecoration(
        hintText: 'Message',
        hintStyle: textStyle?.copyWith(color: scheme.onSurfaceVariant),
        filled: false,
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: Spacing.m),
      ),
    );
    if (_isDesktop) {
      field = CallbackShortcuts(
        bindings: {
          if (_emojiOpen)
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                setState(() => _emojiOpen = false)
          else if (widget.onCancel != null &&
              (widget.replyTo != null || widget.editing != null))
            const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel!,
          const SingleActivator(LogicalKeyboardKey.enter): () =>
              unawaited(_sendText()),
          const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
              unawaited(_sendText()),
          primaryShortcut(LogicalKeyboardKey.keyV): () => unawaited(_paste()),
          // Formatting, with WhatsApp Desktop's keys.
          primaryShortcut(LogicalKeyboardKey.keyB): () =>
              toggleFormat(_controller, '*'),
          primaryShortcut(LogicalKeyboardKey.keyI): () =>
              toggleFormat(_controller, '_'),
          primaryShortcut(LogicalKeyboardKey.keyX, shift: true): () =>
              toggleFormat(_controller, '~'),
          primaryShortcut(LogicalKeyboardKey.keyM, shift: true): () =>
              toggleFormat(_controller, '```'),
        },
        child: field,
      );
    }

    final recording = _voice.isRecording;
    return PopScope(
      // Back closes the emoji panel, or throws a recording away, before it
      // leaves the chat.
      canPop: !_emojiOpen && !recording,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (recording) {
          unawaited(_discardVoice());
        } else {
          setState(() => _emojiOpen = false);
        }
      },
      child: Material(
        color: scheme.surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s,
              Spacing.s,
              Spacing.s,
              Spacing.s,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.editing != null || widget.replyTo != null)
                  _ContextBar(
                    peerId: widget.peerId,
                    replyTo: widget.replyTo,
                    editing: widget.editing,
                    onCancel: widget.onCancel,
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: recording
                          ? _RecordingBar(
                              recorder: _voice,
                              onDiscard: () => unawaited(_discardVoice()),
                              onSend: () => unawaited(_finishVoice()),
                            )
                          : _Pill(
                              leading: IconButton(
                                tooltip: _emojiOpen && !_isDesktop
                                    ? 'Keyboard'
                                    : 'Emoji',
                                isSelected: _emojiOpen,
                                color: scheme.onSurfaceVariant,
                                style: _Pill.iconStyle,
                                icon: const Icon(Icons.emoji_emotions_outlined),
                                selectedIcon: Icon(
                                  _isDesktop
                                      ? Icons.emoji_emotions
                                      : Icons.keyboard_outlined,
                                  color: scheme.primary,
                                ),
                                onPressed: _toggleEmoji,
                              ),
                              field: field,
                              trailing: [
                                Builder(
                                  builder: (anchor) => IconButton(
                                    tooltip: 'Attach',
                                    color: scheme.onSurfaceVariant,
                                    style: _Pill.iconStyle,
                                    icon: const Icon(Icons.attach_file_rounded),
                                    onPressed: () => unawaited(_attach(anchor)),
                                  ),
                                ),
                                if (_hasCamera && !hasText)
                                  IconButton(
                                    tooltip: 'Camera',
                                    color: scheme.onSurfaceVariant,
                                    style: _Pill.iconStyle,
                                    icon: const Icon(
                                      Icons.photo_camera_outlined,
                                    ),
                                    onPressed: _capture,
                                  ),
                              ],
                            ),
                    ),
                    const SizedBox(width: Spacing.s),
                    AnimatedSwitcher(
                      duration: Durations.short4,
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: recording
                          ? ComposerButton(
                              key: const ValueKey('send voice'),
                              tooltip: 'Send voice note',
                              onPressed: () => unawaited(_finishVoice()),
                              icon: Icons.send_rounded,
                            )
                          : hasText || widget.editing != null
                          ? ComposerButton(
                              key: ValueKey(
                                widget.editing == null ? 'send' : 'save',
                              ),
                              tooltip: widget.editing == null ? 'Send' : 'Save',
                              onPressed: hasText ? _sendText : null,
                              icon: widget.editing == null
                                  ? Icons.send_rounded
                                  : Icons.check_rounded,
                            )
                          : ComposerButton(
                              key: const ValueKey('record'),
                              tooltip: 'Record a voice note',
                              icon: Icons.mic_rounded,
                              onPressed: () => unawaited(_startVoice()),
                            ),
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: Durations.medium1,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _emojiOpen
                      ? Padding(
                          padding: const EdgeInsets.only(top: Spacing.s),
                          child: ClipRRect(
                            borderRadius: Radii.largeAll,
                            child: EmojiPanel(
                              controller: _controller,
                              height: _isDesktop ? 320 : 280,
                            ),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Replying to …" or "Editing message" above the field, with a cancel
/// button.
class _ContextBar extends ConsumerWidget {
  const _ContextBar({
    required this.peerId,
    required this.replyTo,
    required this.editing,
    required this.onCancel,
  });

  final String peerId;
  final MessageRow? replyTo;
  final MessageRow? editing;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final peer = ref.watch(peerProvider(peerId)).value;
    final target = editing ?? replyTo!;
    final title = editing != null
        ? 'Editing message'
        : 'Replying to ${target.outgoing ? 'yourself' : peer?.displayName ?? 'them'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: Radii.mediumAll,
          border: Border(left: BorderSide(color: scheme.primary, width: 3)),
        ),
        padding: const EdgeInsets.only(left: Spacing.m),
        child: Row(
          children: [
            Icon(
              editing != null ? Icons.edit_outlined : Icons.reply,
              size: 18,
              color: scheme.primary,
            ),
            const SizedBox(width: Spacing.s),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                  Text(
                    quoteText(target),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: editing != null ? 'Cancel edit' : 'Cancel reply',
              icon: const Icon(Icons.close),
              onPressed: onCancel,
            ),
          ],
        ),
      ),
    );
  }
}

/// The rounded field: [leading] (emoji), the text, then [trailing] (attach,
/// camera). Icons stay at the bottom as the text grows to more lines.
/// The bar while a voice note is recorded, in the field's place: Discard,
/// a dot (red while recording) and the time, and Pause or Resume. It takes
/// the keyboard focus so that on desktop Esc discards and Enter sends.
class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.recorder,
    required this.onDiscard,
    required this.onSend,
  });

  final VoiceRecorder recorder;
  final VoidCallback onDiscard;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final paused = recorder.isPaused;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onDiscard,
        const SingleActivator(LogicalKeyboardKey.enter): onSend,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): onSend,
      },
      child: Focus(
        autofocus: true,
        child: _Pill(
          leading: IconButton(
            tooltip: 'Discard',
            color: scheme.error,
            style: _Pill.iconStyle,
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: onDiscard,
          ),
          field: SizedBox(
            height: ComposerButton.size,
            child: Row(
              children: [
                _RecordingDot(paused: paused),
                const SizedBox(width: Spacing.s),
                Text(
                  formatDuration(recorder.elapsed),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: Spacing.s),
                Flexible(
                  child: Text(
                    paused ? 'Paused' : 'Recording',
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          trailing: [
            IconButton(
              tooltip: paused ? 'Resume' : 'Pause',
              color: scheme.onSurfaceVariant,
              style: _Pill.iconStyle,
              icon: Icon(paused ? Icons.mic_rounded : Icons.pause_rounded),
              onPressed: () =>
                  unawaited(paused ? recorder.resume() : recorder.pause()),
            ),
          ],
        ),
      ),
    );
  }
}

/// Red and pulsing while recording; still and grey while paused.
class _RecordingDot extends StatefulWidget {
  const _RecordingDot({required this.paused});

  final bool paused;

  @override
  State<_RecordingDot> createState() => _RecordingDotState();
}

class _RecordingDotState extends State<_RecordingDot>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: Durations.extralong4,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_RecordingDot old) {
    super.didUpdateWidget(old);
    if (old.paused != widget.paused) _sync();
  }

  void _sync() {
    // Still when the system asks for no animations.
    final still = widget.paused || MediaQuery.disableAnimationsOf(context);
    if (still) {
      _pulse
        ..stop()
        ..value = 1;
    } else {
      unawaited(_pulse.repeat(reverse: true));
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 1.0).animate(_pulse),
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: widget.paused ? scheme.onSurfaceVariant : scheme.error,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.leading,
    required this.field,
    required this.trailing,
  });

  /// The icons on the pill: 48 square like the send button, on desktop
  /// too (where buttons are otherwise compact, 40).
  static final iconStyle = IconButton.styleFrom(
    fixedSize: const Size.square(ComposerButton.size),
    minimumSize: const Size.square(ComposerButton.size),
    visualDensity: VisualDensity.standard,
  );

  final Widget leading;
  final Widget field;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(ComposerButton.size / 2),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ComposerButton.size),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          leading,
          Expanded(child: field),
          ...trailing,
          const SizedBox(width: Spacing.xs),
        ],
      ),
    ),
  );
}
