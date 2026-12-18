import 'package:material_ui/material_ui.dart';

/// WhatsApp-style formatting in message text. The text is sent as typed, so
/// devices without formatting (1.x) show the markers.
///
/// | Typed | Shows |
/// |---|---|
/// | `*bold*` | **bold** |
/// | `_italic_` | *italic* |
/// | `~strike~` | strikethrough |
/// | `` `code` `` | inline monospace |
/// | ```` ```block``` ```` | monospace, may span lines |
/// | `- item` / `* item` at a line start | • item |
/// | `> quote` at a line start | a quote bar |
///
/// Like WhatsApp, a marker only counts at a word boundary: it opens before a
/// non-space and after a space, punctuation or the start, and closes after a
/// non-space and before a space, punctuation or the end, on the same line.
/// So `snake_case_names`, `2*3*4` and `* not bold *` stay as they are.
/// Bold, italic and strikethrough nest (`*_both_*`); code doesn't.
enum TextFormat { bold, italic, strike, code }

/// A piece of formatted text: what it says and how it looks. Markers are
/// the `*`, `_`, … themselves.
class FormatRun {
  const FormatRun(this.text, this.formats, {this.marker = false});

  final String text;
  final Set<TextFormat> formats;
  final bool marker;

  @override
  String toString() => marker ? '[$text]' : '$text$formats';
}

const _inlineMarkers = {
  '*': TextFormat.bold,
  '_': TextFormat.italic,
  '~': TextFormat.strike,
  '`': TextFormat.code,
};

/// The bar a quoted line starts with when shown.
const quoteBar = '\u258D';

final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _fence = RegExp(r'```([\s\S]+?)```');
final _bullet = RegExp(r'^([ \t]*)[-*] ', multiLine: true);
final _quote = RegExp(r'^> ?', multiLine: true);

bool _isWord(String s, int i) =>
    i >= 0 && i < s.length && _wordChar.hasMatch(s[i]);

bool _isSpace(String c) => c.trim().isEmpty;

/// Splits [text] into runs. With [display] false every character of [text]
/// is in exactly one run, markers included (for the message field, which
/// must show what was typed). With [display] true list and quote lines are
/// rewritten for showing (`• `, [quoteBar]).
List<FormatRun> parseFormatting(String text, {bool display = false}) {
  final runs = <FormatRun>[];
  var at = 0;
  for (final m in _fence.allMatches(text)) {
    if (m.start > at) {
      _inline(_lines(text.substring(at, m.start), display), const {}, runs);
    }
    runs
      ..add(const FormatRun('```', {}, marker: true))
      ..add(FormatRun(m[1]!, const {TextFormat.code}))
      ..add(const FormatRun('```', {}, marker: true));
    at = m.end;
  }
  if (at < text.length) {
    _inline(_lines(text.substring(at), display), const {}, runs);
  }
  return runs;
}

String _lines(String s, bool display) => display
    ? s
          .replaceAllMapped(_bullet, (m) => '${m[1]}• ')
          .replaceAll(_quote, '$quoteBar ')
    : s;

void _inline(String s, Set<TextFormat> formats, List<FormatRun> runs) {
  final plain = StringBuffer();
  void flush() {
    if (plain.isEmpty) return;
    runs.add(FormatRun(plain.toString(), formats));
    plain.clear();
  }

  var i = 0;
  while (i < s.length) {
    final c = s[i];
    final format = _inlineMarkers[c];
    final close = format == null ? -1 : _closing(s, i);
    if (format == null || close < 0) {
      plain.write(c);
      i++;
      continue;
    }
    flush();
    final inner = s.substring(i + 1, close);
    runs.add(FormatRun(c, formats, marker: true));
    if (format == TextFormat.code) {
      runs.add(FormatRun(inner, {...formats, TextFormat.code}));
    } else {
      _inline(inner, {...formats, format}, runs);
    }
    runs.add(FormatRun(c, formats, marker: true));
    i = close + 1;
  }
  flush();
}

/// Where the marker opening at [open] closes, or -1.
int _closing(String s, int open) {
  final c = s[open];
  final opens =
      !_isWord(s, open - 1) &&
      (open == 0 || s[open - 1] != c) &&
      open + 1 < s.length &&
      !_isSpace(s[open + 1]) &&
      s[open + 1] != c;
  if (!opens) return -1;
  for (var j = open + 2; j < s.length; j++) {
    final d = s[j];
    if (d == '\n') return -1;
    if (d == c &&
        !_isSpace(s[j - 1]) &&
        !_isWord(s, j + 1) &&
        (j + 1 >= s.length || s[j + 1] != c)) {
      return j;
    }
  }
  return -1;
}

/// [text] without its markers, for one-line previews, quotes and
/// notifications: bullets shown as `•`, quotes keep their `>`.
String plainMessage(String text) {
  final out = StringBuffer();
  for (final run in parseFormatting(text)) {
    if (!run.marker) out.write(run.text);
  }
  return out.toString().replaceAllMapped(_bullet, (m) => '${m[1]}• ');
}

/// The look of [formats] on top of [base].
TextStyle styleFor(Set<TextFormat> formats, TextStyle base) {
  if (formats.isEmpty) return base;
  final code = formats.contains(TextFormat.code);
  return base.copyWith(
    fontWeight: formats.contains(TextFormat.bold) ? FontWeight.w700 : null,
    fontStyle: formats.contains(TextFormat.italic) ? FontStyle.italic : null,
    decoration: formats.contains(TextFormat.strike)
        ? TextDecoration.lineThrough
        : null,
    fontFamily: code ? 'monospace' : null,
    fontFamilyFallback: code
        ? const ['Roboto Mono', 'Menlo', 'Consolas', 'Courier New']
        : null,
    backgroundColor: code ? base.color?.withValues(alpha: 0.08) : null,
  );
}

/// [text] formatted for showing in a message: markers hidden, list and
/// quote lines drawn. [accent] colours the quote bar.
TextSpan formattedMessage(
  String text, {
  required TextStyle style,
  required Color accent,
}) => TextSpan(
  style: style,
  children: [
    for (final run in parseFormatting(text, display: true))
      if (!run.marker) ..._withQuoteBars(run, style, accent),
  ],
);

Iterable<InlineSpan> _withQuoteBars(
  FormatRun run,
  TextStyle base,
  Color accent,
) sync* {
  final style = styleFor(run.formats, base);
  if (run.formats.contains(TextFormat.code) || !run.text.contains(quoteBar)) {
    yield TextSpan(text: run.text, style: style);
    return;
  }
  final parts = run.text.split(quoteBar);
  for (final (i, part) in parts.indexed) {
    if (i > 0) {
      yield TextSpan(
        text: quoteBar,
        style: style.copyWith(color: accent, fontWeight: FontWeight.w900),
      );
    }
    if (part.isNotEmpty) yield TextSpan(text: part, style: style);
  }
}

/// The message field: shows formatting while typing, with the markers kept
/// but faded, like WhatsApp.
class FormattingTextController extends TextEditingController {
  FormattingTextController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? DefaultTextStyle.of(context).style;
    final runs = parseFormatting(text);
    if (runs.every((r) => !r.marker)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final faded = base.copyWith(
      color: (base.color ?? Theme.of(context).colorScheme.onSurface).withValues(
        alpha: 0.45,
      ),
    );
    return TextSpan(
      style: base,
      children: [
        for (final run in runs)
          TextSpan(
            text: run.text,
            style: run.marker ? faded : styleFor(run.formats, base),
          ),
      ],
    );
  }
}

/// The formatting offered for selected text: label and marker.
const formatActions = [
  ('Bold', '*'),
  ('Italic', '_'),
  ('Strikethrough', '~'),
  ('Monospace', '```'),
];

/// Wraps the selection of [controller] in [marker] (`*`, `_`, `~`, ```` ``` ````),
/// or takes the markers away when it already is. Spaces at the ends of the
/// selection stay outside, since a marker next to a space doesn't count.
/// Does nothing without a selection.
void toggleFormat(TextEditingController controller, String marker) {
  final value = controller.value;
  final sel = value.selection;
  if (!sel.isValid || sel.isCollapsed) return;
  final text = value.text;
  var start = sel.start;
  var end = sel.end;
  while (start < end && _isSpace(text[start])) {
    start++;
  }
  while (end > start && _isSpace(text[end - 1])) {
    end--;
  }
  if (start == end) return;
  final n = marker.length;
  final wrapped =
      start >= n &&
      end + n <= text.length &&
      text.substring(start - n, start) == marker &&
      text.substring(end, end + n) == marker;
  if (wrapped) {
    controller.value = TextEditingValue(
      text: text
          .replaceRange(end, end + n, '')
          .replaceRange(start - n, start, ''),
      selection: TextSelection(baseOffset: start - n, extentOffset: end - n),
    );
  } else {
    controller.value = TextEditingValue(
      text: text
          .replaceRange(end, end, marker)
          .replaceRange(start, start, marker),
      selection: TextSelection(baseOffset: start + n, extentOffset: end + n),
    );
  }
}
