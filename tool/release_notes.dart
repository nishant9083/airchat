// Prints one version's CHANGELOG section, for the GitHub Release text.
//
//   dart run tool/release_notes.dart 2.0.0 [CHANGELOG.md]
//
// Exits 1 if the CHANGELOG has no section for the version, so a release
// can't go out without notes. Used by .github/workflows/release.yml.
import 'dart:io';

import 'package:airchat/features/whats_new/release_notes.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/release_notes.dart <version> [file]');
    exit(2);
  }
  final version = args[0].replaceFirst(RegExp('^v'), '');
  final file = File(args.length > 1 ? args[1] : 'CHANGELOG.md');
  final notes = ReleaseNotes.find(file.readAsStringSync(), version);
  if (notes == null || notes.markdown.isEmpty) {
    stderr.writeln('CHANGELOG has no "## $version" section with notes.');
    exit(1);
  }
  stdout.writeln(notes.markdown);
}
