import 'dart:io';

import 'package:airchat/features/whats_new/release_notes.dart';
import 'package:flutter_test/flutter_test.dart';

const _log = '''
# Changelog

## 2.0.0: Big one (2026-12-20)

### Added
- **QR codes** to connect,
  verified by key.
- Calls with `WebRTC`; see [calls](docs/calls.md).

Plain paragraph
continues here.

## 2.0.0-beta.1

- beta only

## 1.1.0: Stable base (M1)

- old
''';

void main() {
  test('finds a section by version, with its title', () {
    final n = ReleaseNotes.find(_log, '2.0.0')!;
    expect(n.title, 'Big one (2026-12-20)');
    expect(n.markdown, startsWith('### Added'));
    expect(n.markdown, isNot(contains('beta only')));
  });

  test('does not match prefixes or other versions', () {
    expect(ReleaseNotes.find(_log, '2.0'), isNull);
    expect(ReleaseNotes.find(_log, '0.0'), isNull);
    expect(ReleaseNotes.find(_log, '1.1.0')!.markdown, '- old');
    expect(ReleaseNotes.find(_log, '2.0.0-beta.1')!.markdown, '- beta only');
  });

  test('blocks: headings, bullets with continuations, paragraphs, '
      'marks removed', () {
    final b = ReleaseNotes.find(_log, '2.0.0')!.blocks;
    expect(b.map((x) => x.kind), [
      NoteKind.heading,
      NoteKind.bullet,
      NoteKind.bullet,
      NoteKind.paragraph,
    ]);
    expect(b[1].text, 'QR codes to connect, verified by key.');
    expect(b[2].text, 'Calls with WebRTC; see calls.');
    expect(b[3].text, 'Plain paragraph continues here.');
  });

  test('handles Windows line endings', () {
    final n = ReleaseNotes.find(_log.replaceAll('\n', '\r\n'), '1.1.0');
    expect(n!.markdown, '- old');
  });

  test("the repo's CHANGELOG has notes for the pubspec version, or an "
      'Unreleased section on top', () {
    final changelog = File('CHANGELOG.md').readAsStringSync();
    final version = RegExp(
      r'^version: *([^+\s]+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1)!;
    final first = RegExp(
      r'^## (.*)$',
      multiLine: true,
    ).firstMatch(changelog)!.group(1)!;
    expect(
      first.startsWith('Unreleased') ||
          ReleaseNotes.find(changelog, version) != null,
      isTrue,
      reason: 'top section "$first", version $version',
    );
  });
}
