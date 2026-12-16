import 'dart:async';
import 'dart:io';

import 'package:airchat/app/shortcuts.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/media_selection.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:airchat/features/chat/typing.dart';
import 'package:airchat/features/chat/widgets/audio_recorder.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/emoji/emoji_panel.dart';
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
  final _controller = TextEditingController();
  final _focus = FocusNode();
  late final _typing = TypingSender(
    send: (typing) =>
        sendTyping(ref.read(connectionServiceProvider), widget.peerId, typing),
  );

  static bool get _isDesktop => isDesktop;
  static bool get _hasCamera => Platform.isAndroid || Platform.isIOS;

  /// The emoji panel is showing.
  bool _emojiOpen = false;

  @override
  void initState() {
    super.initState();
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
      if (files.isNotEmpty) return await _sendPasted(files);
      final image = await Pasteboard.image;
      if (image != null && image.isNotEmpty) {
        return await _sendPasted([await savePastedImage(image)]);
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

  Future<void> _sendPasted(List<String> paths) async {
    if (!mounted) return;
    final name =
        ref.read(peerProvider(widget.peerId)).value?.displayName ?? 'this chat';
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

  Future<void> _attach() async {
    final picker = await showAttachmentSheet(context, camera: _hasCamera);
    if (picker == null || !mounted) return;
    await picker(ref.read(chatServiceProvider), widget.peerId, _snack);
    widget.onSent?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasText = _controller.text.trim().isNotEmpty;

    Widget field = TextField(
      controller: _controller,
      focusNode: _focus,
      minLines: 1,
      maxLines: 6,
      textCapitalization: TextCapitalization.sentences,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      contentInsertionConfiguration: ContentInsertionConfiguration(
        allowedMimeTypes: keyboardImageTypes.keys.toList(),
        onContentInserted: (content) => unawaited(_insertFromKeyboard(content)),
      ),
      decoration: InputDecoration(
        hintText: 'Message',
        isDense: true,
        fillColor: scheme.surfaceContainerHigh,
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(Radii.xl)),
          borderSide: BorderSide.none,
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(Radii.xl)),
          borderSide: BorderSide.none,
        ),
        prefixIcon: IconButton(
          tooltip: _emojiOpen && !_isDesktop ? 'Keyboard' : 'Emoji',
          isSelected: _emojiOpen,
          icon: const Icon(Icons.emoji_emotions_outlined),
          selectedIcon: Icon(
            _isDesktop ? Icons.emoji_emotions : Icons.keyboard_outlined,
          ),
          onPressed: _toggleEmoji,
        ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Attach',
              icon: const Icon(Icons.attach_file),
              onPressed: _attach,
            ),
            if (_hasCamera && !hasText)
              IconButton(
                tooltip: 'Camera',
                icon: const Icon(Icons.photo_camera_outlined),
                onPressed: () => openCamera(
                  ref.read(chatServiceProvider),
                  widget.peerId,
                  _snack,
                ),
              ),
          ],
        ),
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
        },
        child: field,
      );
    }

    return PopScope(
      // Back closes the emoji panel before it leaves the chat.
      canPop: !_emojiOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _emojiOpen = false);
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
                    Expanded(child: field),
                    const SizedBox(width: Spacing.s),
                    AnimatedSwitcher(
                      duration: Durations.short4,
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: hasText || widget.editing != null
                          ? IconButton.filled(
                              key: ValueKey(
                                widget.editing == null ? 'send' : 'save',
                              ),
                              tooltip: widget.editing == null ? 'Send' : 'Save',
                              onPressed: hasText ? _sendText : null,
                              icon: Icon(
                                widget.editing == null
                                    ? Icons.send_rounded
                                    : Icons.check,
                              ),
                            )
                          : AudioRecorderWidget(
                              key: const ValueKey('record'),
                              onRecordingComplete: _sendVoiceNote,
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

/// Asks what to attach. Completes with the picker to run, or null if
/// dismissed.
Future<AttachmentPicker?> showAttachmentSheet(
  BuildContext context, {
  required bool camera,
}) => showModalBottomSheet<AttachmentPicker>(
  context: context,
  builder: (context) {
    Widget option(IconData icon, String label, AttachmentPicker picker) =>
        _AttachmentOption(
          icon: icon,
          label: label,
          onTap: () => Navigator.pop(context, picker),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.xl),
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          spacing: Spacing.l,
          runSpacing: Spacing.l,
          children: [
            if (camera)
              option(Icons.photo_camera_outlined, 'Camera', openCamera),
            option(Icons.image_outlined, 'Photo', pickImage),
            option(Icons.movie_outlined, 'Video', pickVideo),
            option(
              Icons.audio_file_outlined,
              'Audio',
              (chat, peer, snack) =>
                  pickFile(MessageKind.audio, chat, peer, snack),
            ),
            option(
              Icons.insert_drive_file_outlined,
              'Document',
              (chat, peer, snack) =>
                  pickFile(MessageKind.file, chat, peer, snack),
            ),
          ],
        ),
      ),
    );
  },
);

class _AttachmentOption extends StatelessWidget {
  const _AttachmentOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: Radii.largeAll,
      child: SizedBox(
        width: 80,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s),
          child: Column(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: scheme.secondaryContainer,
                child: Icon(icon, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(height: Spacing.s),
              Text(label, style: Theme.of(context).textTheme.labelMedium),
            ],
          ),
        ),
      ),
    );
  }
}
