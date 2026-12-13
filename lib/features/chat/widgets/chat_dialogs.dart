import 'package:material_ui/material_ui.dart';

/// Asks before deleting [count] messages. When [hasMedia], offers to delete
/// the files from the device too.
///
/// Completes with `(deleteMedia: …)` when confirmed, or null when cancelled.
Future<({bool deleteMedia})?> confirmDeleteMessages(
  BuildContext context, {
  required int count,
  required bool hasMedia,
}) => _confirmWithMediaOption(
  context,
  title: count == 1 ? 'Delete message?' : 'Delete $count messages?',
  action: 'Delete',
  showMediaOption: hasMedia,
);

/// Asks before clearing a whole conversation.
Future<({bool deleteMedia})?> confirmClearChat(BuildContext context) =>
    _confirmWithMediaOption(
      context,
      title: 'Clear this chat?',
      message: 'Messages are removed from this device only.',
      action: 'Clear',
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
