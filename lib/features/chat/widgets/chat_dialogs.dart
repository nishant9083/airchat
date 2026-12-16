import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What to delete, from [confirmDeleteMessages].
typedef DeleteChoice = ({bool forEveryone, bool deleteMedia});

/// Asks before deleting [count] messages: for this device only, or (when
/// [canDeleteForEveryone]: all are this user's and were sent) for everyone.
/// When [hasMedia], offers to delete the files from this device too.
///
/// Completes with the choice, or null when cancelled.
Future<DeleteChoice?> confirmDeleteMessages(
  BuildContext context, {
  required int count,
  required bool hasMedia,
  bool canDeleteForEveryone = false,
}) {
  var deleteMedia = false;
  return showDialog<DeleteChoice>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final danger = TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        );
        return AlertDialog(
          title: Text(
            count == 1 ? 'Delete message?' : 'Delete $count messages?',
          ),
          content: hasMedia
              ? CheckboxListTile(
                  value: deleteMedia,
                  onChanged: (v) => setState(() => deleteMedia = v ?? false),
                  title: const Text('Also delete media from this device'),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                )
              : null,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            if (canDeleteForEveryone)
              TextButton(
                style: danger,
                onPressed: () => Navigator.pop(context, (
                  forEveryone: true,
                  deleteMedia: true,
                )),
                child: const Text('Delete for everyone'),
              ),
            TextButton(
              style: danger,
              onPressed: () => Navigator.pop(context, (
                forEveryone: false,
                deleteMedia: deleteMedia,
              )),
              child: const Text('Delete for me'),
            ),
          ],
        );
      },
    ),
  );
}

/// Picks chats to forward to. Completes with their ids, or null.
Future<List<String>?> pickForwardTargets(BuildContext context) =>
    showDialog<List<String>>(
      context: context,
      builder: (context) => const _ForwardDialog(),
    );

class _ForwardDialog extends ConsumerStatefulWidget {
  const _ForwardDialog();

  @override
  ConsumerState<_ForwardDialog> createState() => _ForwardDialogState();
}

class _ForwardDialogState extends ConsumerState<_ForwardDialog> {
  final _chosen = <String>{};

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatListProvider).value ?? const [];
    return AlertDialog(
      title: const Text('Forward to'),
      contentPadding: const EdgeInsets.symmetric(vertical: Spacing.l),
      content: SizedBox(
        width: 360,
        height: 400,
        child: chats.isEmpty
            ? const Center(child: Text('No chats yet'))
            : ListView(
                children: [
                  for (final c in chats)
                    CheckboxListTile(
                      value: _chosen.contains(c.peer.id),
                      onChanged: (v) => setState(
                        () => v ?? false
                            ? _chosen.add(c.peer.id)
                            : _chosen.remove(c.peer.id),
                      ),
                      secondary: PeerAvatar(name: c.peer.displayName),
                      title: Text(c.peer.displayName),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, _chosen.toList()),
          child: Text(
            _chosen.length < 2 ? 'Forward' : 'Forward to ${_chosen.length}',
          ),
        ),
      ],
    );
  }
}

/// Asks before clearing a whole conversation, or [count] of them.
Future<({bool deleteMedia})?> confirmClearChat(
  BuildContext context, {
  int count = 1,
}) => _confirmWithMediaOption(
  context,
  title: count == 1 ? 'Clear this chat?' : 'Clear $count chats?',
  message: 'Messages are removed from this device only.',
  action: 'Clear',
  showMediaOption: true,
);

/// Asks before deleting the chats with [names] and their contacts.
Future<({bool deleteMedia})?> confirmDeleteChats(
  BuildContext context, {
  required List<String> names,
}) => names.length == 1
    ? confirmDeleteChat(context, name: names.single)
    : _confirmWithMediaOption(
        context,
        title: 'Delete ${names.length} chats?',
        message:
            'The conversations with ${names.join(', ')} are removed from '
            'this device only.',
        action: 'Delete',
        showMediaOption: true,
      );

/// Asks before deleting a whole conversation and its contact.
Future<({bool deleteMedia})?> confirmDeleteChat(
  BuildContext context, {
  required String name,
}) => _confirmWithMediaOption(
  context,
  title: 'Delete chat with $name?',
  message: 'The conversation is removed from this device only.',
  action: 'Delete',
  showMediaOption: true,
);

Future<({bool deleteMedia})?> _confirmWithMediaOption(
  BuildContext context, {
  required String title,
  String? message,
  required String action,
  required bool showMediaOption,
}) {
  var deleteMedia = false;
  return showDialog<({bool deleteMedia})>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message != null) Text(message),
            if (showMediaOption)
              CheckboxListTile(
                value: deleteMedia,
                onChanged: (v) => setState(() => deleteMedia = v ?? false),
                title: const Text('Also delete media from this device'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, (deleteMedia: deleteMedia)),
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}
