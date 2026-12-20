import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Ctrl+[key] on Windows and Linux, Cmd+[key] on macOS.
SingleActivator primaryShortcut(LogicalKeyboardKey key, {bool shift = false}) =>
    SingleActivator(
      key,
      control: !Platform.isMacOS,
      meta: Platform.isMacOS,
      shift: shift,
    );

/// The modifier's name as shown to the user.
String get primaryModifierLabel => Platform.isMacOS ? '⌘' : 'Ctrl';

/// Every keyboard shortcut, as listed in the shortcuts dialog and in
/// docs/platforms/desktop.md. Keep the three in step.
List<(String, String)> shortcutList() {
  final m = primaryModifierLabel;
  return [
    ('$m+1 / 2 / 3', 'Chats, Nearby, Calls'),
    ('$m+K', 'Search the list'),
    ('$m+F', 'Search in the open chat'),
    ('$m+V', 'Paste text, an image or copied files'),
    ('$m+B / $m+I', 'Bold / italic for the selected text'),
    ('$m+Shift+X / $m+Shift+M', 'Strikethrough / monospace'),
    ('$m+Z / $m+Shift+Z', 'Undo / redo in the photo editor'),
    ('Enter', 'Send'),
    ('Shift+Enter', 'New line'),
    ('Esc', 'Cancel reply or edit, close search, close the chat'),
    ('$m+,', 'Settings'),
    ('$m+/', 'This list'),
  ];
}

Future<void> showShortcutsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Keyboard shortcuts'),
      content: SizedBox(
        width: 420,
        child: Table(
          columnWidths: const {0: IntrinsicColumnWidth()},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            for (final (keys, action) in shortcutList())
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 24, bottom: 10),
                    child: Text(
                      keys,
                      style: text.labelLarge?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(action, style: text.bodyMedium),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  },
);
