import 'dart:async';
import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/features/chat/media_editor/photo_export.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:airchat/features/chat/widgets/media_send_preview.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart'
    show fileIconFor;
import 'package:airchat/features/home/widgets/chat_list.dart' show filterChats;
import 'package:airchat/features/share/shared_content.dart';
import 'package:airchat/shared/widgets/empty_state.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Sends [content] to each chat in [peerIds]: photos and videos (with
/// their [captions]), other files, then the [text] as a message. Messages
/// to devices that are away wait in the outbox like any other. The copies
/// AirChat made for the share are deleted afterwards (each send keeps its
/// own copy).
Future<void> sendShared(
  ChatService chat, {
  required List<String> peerIds,
  required SharedContent content,
  List<String>? media,
  Map<String, String?> captions = const {},
  String? text,
}) async {
  final photos = media ?? content.media;
  final message = text?.trim() ?? '';
  try {
    for (final peerId in peerIds) {
      for (final path in [...photos, ...content.documents]) {
        await chat.sendAttachment(
          peerId,
          sourcePath: path,
          name: p.basename(path),
          kind: messageKindForPath(path),
          caption: captions[path],
        );
      }
      if (message.isNotEmpty) await chat.sendText(peerId, message);
    }
  } finally {
    await content.discard();
  }
}

/// "Send to…": shown when another app shares something to AirChat. Pick
/// one or more chats (search to find them), edit the message for shared
/// text or a link, add captions to photos and videos, and send. Sending to
/// one chat opens it; to several, shows how many it went to.
class SharePage extends ConsumerStatefulWidget {
  const SharePage({super.key, required this.content});

  final SharedContent content;

  @override
  ConsumerState<SharePage> createState() => _SharePageState();
}

class _SharePageState extends ConsumerState<SharePage> {
  final _search = TextEditingController();
  late final _message = TextEditingController(text: widget.content.text);
  final _chosen = <String>[];
  bool _sending = false;
  bool _sent = false;

  SharedContent get _content => widget.content;

  @override
  void dispose() {
    _search.dispose();
    _message.dispose();
    super.dispose();
  }

  void _toggle(String peerId) => setState(() {
    if (!_chosen.remove(peerId)) _chosen.add(peerId);
  });

  String _nameOf(String peerId, List<PeerRow> peers) {
    for (final peer in peers) {
      if (peer.id == peerId) return peer.displayName;
    }
    return peerId;
  }

  Future<void> _send(List<PeerRow> peers) async {
    if (_chosen.isEmpty || _sending) return;
    final names = [for (final id in _chosen) _nameOf(id, peers)];
    var media = _content.media;
    var captions = const <String, String?>{};
    if (media.isNotEmpty) {
      // Captions, and a last look, like sending from the gallery.
      final chosen = await showMediaSendPreview(
        context,
        paths: media,
        recipient: names.join(', '),
      );
      if (chosen == null || !mounted) return;
      media = [for (final m in chosen) m.path];
      captions = {for (final m in chosen) m.path: m.caption};
    }
    setState(() => _sending = true);
    final chat = ref.read(chatServiceProvider);
    final peerIds = List.of(_chosen);
    try {
      await sendShared(
        chat,
        peerIds: peerIds,
        content: _content,
        media: media,
        captions: captions,
        text: _message.text,
      );
    } catch (e) {
      unawaited(deleteEditedCopies(media));
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not send: $e')));
      return;
    }
    // Sent to every chat: the edited copies are in the Sent folder now.
    unawaited(deleteEditedCopies(media));
    _sent = true;
    if (!mounted) return;
    if (peerIds.length == 1) {
      context.pushReplacement(AppRoutes.chatOf(peerIds.single));
    } else {
      final messenger = ScaffoldMessenger.of(context);
      context.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('Sent to ${peerIds.length} chats')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatListProvider);
    final conn = ref.watch(connectionStateProvider);
    final theme = Theme.of(context);
    final peers = <PeerRow>[
      for (final ChatSummary c in chats.value ?? const []) c.peer,
    ];
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        // Cancelled: drop the copies made for the share.
        if (didPop && !_sent) unawaited(_content.discard());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Cancel',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Send to…'),
              Text(
                _content.summary,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.l,
                0,
                Spacing.l,
                Spacing.s,
              ),
              child: SearchBar(
                controller: _search,
                hintText: 'Search chats',
                leading: const Icon(Icons.search),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (_) => setState(() {}),
                trailing: [
                  if (_search.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Clear search',
                      onPressed: () => setState(_search.clear),
                    ),
                ],
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: chats.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: Icons.error_outline,
                  error: true,
                  title: 'Could not load chats',
                  message: '$e',
                ),
                data: (all) {
                  if (all.isEmpty) {
                    return const EmptyState(
                      icon: Icons.forum_outlined,
                      title: 'No chats yet',
                      message:
                          'Open a device under Nearby to start a chat, then '
                          'share again.',
                    );
                  }
                  final shown = filterChats(all, _search.text);
                  if (shown.isEmpty) {
                    return EmptyState(
                      icon: Icons.search_off,
                      title: 'No matches',
                      message: 'No chat matches "${_search.text}".',
                    );
                  }
                  return ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final peer = shown[i].peer;
                      final checked = _chosen.contains(peer.id);
                      return ListTile(
                        shape: const RoundedRectangleBorder(),
                        leading: PeerAvatar(
                          name: peer.displayName,
                          presence: conn.presenceOf(peer.id),
                        ),
                        title: Text(
                          peer.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Checkbox(
                          value: checked,
                          onChanged: _sending ? null : (_) => _toggle(peer.id),
                        ),
                        selected: checked,
                        onTap: _sending ? null : () => _toggle(peer.id),
                      );
                    },
                  );
                },
              ),
            ),
            _Footer(
              content: _content,
              message: _message,
              chosen: [for (final id in _chosen) _nameOf(id, peers)],
              sending: _sending,
              onSend: () => _send(peers),
            ),
          ],
        ),
      ),
    );
  }
}

/// What is being shared, the message field for text, who it goes to and
/// the send button.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.content,
    required this.message,
    required this.chosen,
    required this.sending,
    required this.onSend,
  });

  final SharedContent content;
  final TextEditingController message;
  final List<String> chosen;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final next = content.media.isNotEmpty;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.m),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (content.files.isNotEmpty) ...[
                SizedBox(
                  height: 56,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: content.files.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: Spacing.s),
                    itemBuilder: (_, i) => _Thumb(path: content.files[i]),
                  ),
                ),
                const SizedBox(height: Spacing.s),
              ],
              if (content.text != null) ...[
                TextField(
                  controller: message,
                  minLines: 1,
                  maxLines: 4,
                  enabled: !sending,
                  decoration: const InputDecoration(
                    labelText: 'Message',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: Spacing.s),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      chosen.isEmpty
                          ? 'Choose who to send it to'
                          : chosen.join(', '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: chosen.isEmpty ? scheme.onSurfaceVariant : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: Spacing.m),
                  FilledButton.icon(
                    onPressed: chosen.isEmpty || sending ? null : onSend,
                    icon: sending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(next ? Icons.arrow_forward : Icons.send),
                    label: Text(next ? 'Next' : 'Send'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A shared file in the footer strip: the picture for photos, an icon
/// otherwise.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final image = fileKindFromPath(path) == FileKind.image;
    return Tooltip(
      message: p.basename(path),
      child: ClipRRect(
        borderRadius: Radii.smallAll,
        child: SizedBox.square(
          dimension: 56,
          child: image
              ? Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: 168,
                  errorBuilder: (_, _, _) => _icon(scheme),
                )
              : _icon(scheme),
        ),
      ),
    );
  }

  Widget _icon(ColorScheme scheme) => ColoredBox(
    color: scheme.surfaceContainerHighest,
    child: Icon(fileIconFor(path), color: scheme.onSurfaceVariant),
  );
}
