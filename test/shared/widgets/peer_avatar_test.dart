import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('each contact keeps one colour, whatever the case or spaces', () {
    final a = PeerAvatar.colorsFor('Asha', Brightness.light);
    expect(PeerAvatar.colorsFor('Asha', Brightness.light), a);
    expect(PeerAvatar.colorsFor(' asha ', Brightness.light), a);
  });

  test('names spread over the colours', () {
    final used = {
      for (final name in [
        'Asha',
        'Bob',
        'Chen',
        'Dana',
        'Eli',
        'Farah',
        'Gus',
        'Hana',
        'Ivan',
        'Jo',
        'Kai',
        'Lena',
        'Mo',
        'Nia',
        'Omar',
        'Pia',
        'Android',
        'iPhone',
        'Laptop',
        'Windows PC',
      ])
        PeerAvatar.colorsFor(name, Brightness.light).$1,
    };
    expect(used.length, greaterThanOrEqualTo(6));
  });

  test('anagrams no longer share a colour by construction', () {
    // The old sum of code units gave every anagram the same colour.
    final pairs = [('Ami', 'Mia'), ('Leon', 'Noel'), ('Dan', 'And')];
    expect(
      pairs.any(
        (p) =>
            PeerAvatar.colorsFor(p.$1, Brightness.light) !=
            PeerAvatar.colorsFor(p.$2, Brightness.light),
      ),
      isTrue,
    );
  });

  test('every avatar colour has a readable letter (WCAG AA)', () {
    for (final b in Brightness.values) {
      for (var i = 0; i < 200; i++) {
        final (bg, fg) = PeerAvatar.colorsFor('name $i', b);
        expect(contrast(fg, bg), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('the initial is a whole character', () {
    expect(PeerAvatar.initialOf('asha'), 'A');
    expect(PeerAvatar.initialOf('  '), '?');
    expect(PeerAvatar.initialOf('👋🏽 Sam'), '👋🏽');
  });
}
