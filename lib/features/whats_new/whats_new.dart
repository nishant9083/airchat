import 'dart:async';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/whats_new/release_notes.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// "What's new": the current version's CHANGELOG section, shown once after
/// an update and any time from Settings.
///
/// A fresh install records its version in `bootstrap()` and sees nothing;
/// an update (including from 1.x, which stored no version) sees the notes
/// once. See docs/features/settings.md.
class WhatsNew {
  WhatsNew({
    Future<String> Function()? version,
    Future<String> Function()? changelog,
    String? Function()? lastSeen,
    Future<void> Function(String)? markSeen,
  }) : _version = version ?? currentVersion,
       _changelog = changelog ?? (() => rootBundle.loadString('CHANGELOG.md')),
       _lastSeen =
           lastSeen ??
           (() =>
               HiveBoxes.settingsBox.get(SettingsKeys.lastSeenVersion)
                   as String?),
       _markSeen =
           markSeen ??
           ((v) => HiveBoxes.settingsBox.put(SettingsKeys.lastSeenVersion, v));

  final Future<String> Function() _version;
  final Future<String> Function() _changelog;
  final String? Function() _lastSeen;
  final Future<void> Function(String) _markSeen;

  /// The app's version without the build number, e.g. `2.0.0`.
  static Future<String> currentVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  /// The notes to show now, or null. Marks the version as seen either way,
  /// so a version without notes doesn't ask again.
  Future<ReleaseNotes?> pending() async {
    final version = await _version();
    if (_lastSeen() == version) return null;
    await _markSeen(version);
    return ReleaseNotes.find(await _changelog(), version);
  }

  /// This version's notes, for Settings; null when the CHANGELOG has none.
  Future<ReleaseNotes?> current() async =>
      ReleaseNotes.find(await _changelog(), await _version());
}

/// Shows the dialog if this is the first start after an update. Never
/// throws: a missing version or changelog just shows nothing.
Future<void> maybeShowWhatsNew(BuildContext context, {WhatsNew? source}) async {
  try {
    final notes = await (source ?? WhatsNew()).pending();
    if (notes != null && notes.markdown.isNotEmpty && context.mounted) {
      await showWhatsNewDialog(context, notes);
    }
  } catch (e) {
    log("[whats-new] couldn't check: $e");
  }
}

Future<void> showWhatsNewDialog(BuildContext context, ReleaseNotes notes) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("What's new in ${notes.version}"),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(child: ReleaseNotesView(notes)),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );

/// Renders [ReleaseNotes.blocks]: headings, bullets and paragraphs.
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView(this.notes, {super.key});

  final ReleaseNotes notes;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final b in notes.blocks)
          switch (b.kind) {
            NoteKind.heading => Padding(
              padding: const EdgeInsets.only(
                top: Spacing.m,
                bottom: Spacing.xs,
              ),
              child: Text(b.text, style: text.titleSmall),
            ),
            NoteKind.bullet => Padding(
              padding: const EdgeInsets.only(bottom: Spacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(child: Text(b.text, style: text.bodyMedium)),
                ],
              ),
            ),
            NoteKind.paragraph => Padding(
              padding: const EdgeInsets.only(bottom: Spacing.s),
              child: Text(b.text, style: text.bodyMedium),
            ),
          },
      ],
    );
  }
}

/// Settings entry: opens this version's notes.
class WhatsNewTile extends StatelessWidget {
  const WhatsNewTile({super.key, this.source});

  final WhatsNew? source;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.new_releases_outlined),
    title: const Text("What's new"),
    onTap: () => unawaited(() async {
      final notes = await (source ?? WhatsNew()).current();
      if (!context.mounted) return;
      if (notes == null || notes.markdown.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No notes for this version.')),
        );
        return;
      }
      await showWhatsNewDialog(context, notes);
    }()),
  );
}
