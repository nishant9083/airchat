import 'dart:async';
import 'dart:io';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/media_selection.dart';
import 'package:airchat/features/chat/widgets/audio_recorder.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The bar at the bottom of a chat: attachments, the text field, and send
/// or record.
///
/// Messages can be written and sent offline; they wait in the outbox. On
/// desktop, Enter sends and Shift+Enter starts a new line.
class Composer extends ConsumerStatefulWidget {
  const Composer({super.key, required this.peerId, this.onSent});

  final String peerId;

  /// Called after something was sent, so the chat can scroll to it.
  final VoidCallback? onSent;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  static bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  static bool get _hasCamera => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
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
    _controller.clear();
    widget.onSent?.call();
    try {
      await ref.read(chatServiceProvider).sendText(widget.peerId, text);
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
          tooltip: 'Attach',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: _attach,
        ),
        suffixIcon: _hasCamera && !hasText
            ? IconButton(
                tooltip: 'Camera',
                icon: const Icon(Icons.photo_camera_outlined),
                onPressed: () => openCamera(
                  ref.read(chatServiceProvider),
                  widget.peerId,
                  _snack,
                ),
              )
            : null,
      ),
    );
    if (_isDesktop) {
      field = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter): () =>
              unawaited(_sendText()),
          const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
              unawaited(_sendText()),
        },
        child: field,
      );
    }

    return Material(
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
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: field),
              const SizedBox(width: Spacing.s),
              AnimatedSwitcher(
                duration: Durations.short4,
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: hasText
                    ? IconButton.filled(
                        key: const ValueKey('send'),
                        tooltip: 'Send',
                        onPressed: _sendText,
                        icon: const Icon(Icons.send_rounded),
                      )
                    : AudioRecorderWidget(
                        key: const ValueKey('record'),
                        onRecordingComplete: _sendVoiceNote,
                      ),
              ),
            ],
          ),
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
