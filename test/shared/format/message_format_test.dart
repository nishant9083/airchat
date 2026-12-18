import 'package:airchat/shared/format/message_format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// The runs as text: `[*]` for markers, `bold(text)` etc. for formats.
  String describe(String text, {bool display = false}) => [
    for (final r in parseFormatting(text, display: display))
      if (r.marker)
        '[${r.text}]'
      else if (r.formats.isEmpty)
        r.text
      else
        '${(r.formats.map((f) => f.name).toList()..sort()).join('+')}'
            '(${r.text})',
  ].join();

  group('parsing', () {
    test('bold, italic, strikethrough and code', () {
      expect(describe('a *b* c'), 'a [*]bold(b)[*] c');
      expect(describe('_it_'), '[_]italic(it)[_]');
      expect(describe('~no~.'), '[~]strike(no)[~].');
      expect(describe('run `ls -a` now'), 'run [`]code(ls -a)[`] now');
    });

    test('styles nest, code does not', () {
      expect(describe('*_both_*'), '[*][_]bold+italic(both)[_][*]');
      expect(describe('`*raw*`'), '[`]code(*raw*)[`]');
    });

    test('markers count only at word boundaries', () {
      expect(describe('snake_case_name'), 'snake_case_name');
      expect(describe('2*3*4'), '2*3*4');
      expect(describe('* not bold *'), '* not bold *');
      expect(describe('*open only'), '*open only');
      expect(describe('**'), '**');
      expect(describe('a*b*'), 'a*b*');
      // Punctuation around is fine.
      expect(describe('(*yes*)!'), '([*]bold(yes)[*])!');
    });

    test('inline styles stay on one line', () {
      expect(describe('*one\ntwo*'), '*one\ntwo*');
    });

    test('a ``` block is monospace and may span lines', () {
      expect(
        describe('see ```a *b*\nc``` ok'),
        'see [```]code(a *b*\nc)[```] ok',
      );
    });

    test('for the field, every character is kept exactly once', () {
      for (final s in [
        'plain',
        '*b* _i_ ~s~ `c`',
        '```x\ny``` and *z*',
        '- item\n> quote',
        'snake_case *',
      ]) {
        expect(parseFormatting(s).map((r) => r.text).join(), s, reason: s);
      }
    });

    test('shown: lists get bullets and quotes a bar', () {
      expect(describe('- one\n* two', display: true), '• one\n• two');
      expect(describe('> said', display: true), '$quoteBar said');
      // Not in the middle of a line.
      expect(describe('a - b', display: true), 'a - b');
    });
  });

  test('plainMessage drops markers for previews', () {
    expect(plainMessage('*Hi* _there_, ~no~ `x`'), 'Hi there, no x');
    expect(plainMessage('- milk\n- eggs'), '• milk\n• eggs');
    expect(plainMessage('snake_case'), 'snake_case');
  });

  test('formattedMessage hides markers and styles the text', () {
    final span = formattedMessage(
      '*Hi* there',
      style: const TextStyle(fontSize: 16),
      accent: Colors.blue,
    );
    expect(span.toPlainText(), 'Hi there');
    final bold = span.children!.first as TextSpan;
    expect(bold.text, 'Hi');
    expect(bold.style!.fontWeight, FontWeight.w700);
  });

  group('toggleFormat', () {
    TextEditingController field(String text, int start, int end) =>
        TextEditingController.fromValue(
          TextEditingValue(
            text: text,
            selection: TextSelection(baseOffset: start, extentOffset: end),
          ),
        );

    test('wraps the selection and keeps it selected', () {
      final c = field('say hello now', 4, 9);
      toggleFormat(c, '*');
      expect(c.text, 'say *hello* now');
      expect(c.selection, const TextSelection(baseOffset: 5, extentOffset: 10));
    });

    test('spaces at the ends stay outside the markers', () {
      final c = field('say hello now', 3, 10);
      toggleFormat(c, '_');
      expect(c.text, 'say _hello_ now');
    });

    test('toggling again takes the markers away', () {
      final c = field('say hello now', 4, 9);
      toggleFormat(c, '~');
      toggleFormat(c, '~');
      expect(c.text, 'say hello now');
      expect(c.selection, const TextSelection(baseOffset: 4, extentOffset: 9));
    });

    test('nothing happens without a selection', () {
      final c = field('hello', 2, 2);
      toggleFormat(c, '*');
      expect(c.text, 'hello');
    });
  });

  testWidgets('the field shows formatting with the markers faded', (
    tester,
  ) async {
    final c = FormattingTextController(text: 'a *b*');
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TextField(controller: c)),
      ),
    );
    final span = c.buildTextSpan(
      context: tester.element(find.byType(TextField)),
      style: const TextStyle(color: Colors.black),
      withComposing: false,
    );
    expect(span.toPlainText(), 'a *b*');
    final parts = span.children!.cast<TextSpan>();
    expect(parts[2].text, 'b');
    expect(parts[2].style!.fontWeight, FontWeight.w700);
    expect(parts[1].text, '*');
    expect(parts[1].style!.color!.a, lessThan(1));
  });
}
