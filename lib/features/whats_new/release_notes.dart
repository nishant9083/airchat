/// One version's section of `CHANGELOG.md`, parsed for the "what's new"
/// dialog and the GitHub Release text. Pure Dart: `tool/release_notes.dart`
/// runs it without Flutter.
///
/// A section starts at a heading `## <version>` (optionally followed by
/// `: title`, ` (date)` or `-`) and runs to the next `## ` heading.
class ReleaseNotes {
  const ReleaseNotes({
    required this.version,
    required this.title,
    required this.markdown,
  });

  final String version;

  /// The heading's text after the version, e.g. "Stable base (M1)"; may be
  /// empty.
  final String title;

  /// The section's body, without its heading, trimmed.
  final String markdown;

  /// Finds [version]'s section in [changelog]; null if there is none.
  /// `1.2.0` doesn't match `1.2.0-beta` or `11.2.0`.
  static ReleaseNotes? find(String changelog, String version) {
    final lines = changelog.replaceAll('\r\n', '\n').split('\n');
    final heading = RegExp(
      '^## +v?${RegExp.escape(version)}(?=\$|[ :(—–-])[ :—–-]*(.*)\$',
    );
    for (var i = 0; i < lines.length; i++) {
      final m = heading.firstMatch(lines[i]);
      if (m == null) continue;
      final body = <String>[];
      for (var j = i + 1; j < lines.length; j++) {
        if (lines[j].startsWith('## ')) break;
        body.add(lines[j]);
      }
      return ReleaseNotes(
        version: version,
        title: m.group(1)!.trim(),
        markdown: body.join('\n').trim(),
      );
    }
    return null;
  }

  /// The body as blocks for a simple renderer: `### ` headings, `- `
  /// bullets (continuation lines joined), and paragraphs. Bold and code
  /// marks are removed.
  List<NoteBlock> get blocks {
    final out = <NoteBlock>[];
    NoteBlock? open;
    for (final raw in markdown.split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        open = null;
        continue;
      }
      if (line.startsWith('#')) {
        out.add(
          NoteBlock(
            NoteKind.heading,
            _plain(line.replaceFirst(RegExp(r'^#+ *'), '')),
          ),
        );
        open = null;
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        open = NoteBlock(NoteKind.bullet, _plain(line.substring(2)));
        out.add(open);
      } else if (open != null && raw.startsWith(' ')) {
        open.text = '${open.text} ${_plain(line.trim())}';
      } else if (open?.kind == NoteKind.paragraph) {
        open!.text = '${open.text} ${_plain(line.trim())}';
      } else {
        open = NoteBlock(NoteKind.paragraph, _plain(line.trim()));
        out.add(open);
      }
    }
    return out;
  }

  static String _plain(String s) => s
      .replaceAll('**', '')
      .replaceAll('`', '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!);
}

enum NoteKind { heading, bullet, paragraph }

class NoteBlock {
  NoteBlock(this.kind, this.text);

  final NoteKind kind;
  String text;

  @override
  String toString() => '$kind: $text';
}
