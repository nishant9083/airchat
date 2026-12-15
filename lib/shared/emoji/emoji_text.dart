import 'package:characters/characters.dart';

/// Pictographs (😀, ❤️, 👍🏽, 👨‍👩‍👧). The Dart VM supports this property;
/// the analyzer's regex check doesn't know it.
// ignore: valid_regexps
final _pictographic = RegExp(r'\p{Extended_Pictographic}', unicode: true);

/// The letters flags are made of (🇮 + 🇳 = 🇮🇳).
final _regionalIndicator = RegExp(r'[\u{1F1E6}-\u{1F1FF}]', unicode: true);

/// Whether [grapheme] (one user-perceived character) is an emoji: a
/// pictograph with any modifiers, a flag (two regional indicators), or a
/// keycap (1️⃣, #️⃣). Plain digits, letters and symbols like © without the
/// emoji presentation selector are not.
bool isEmojiGrapheme(String grapheme) {
  if (grapheme.isEmpty) return false;
  if (grapheme.contains('⃣')) return true; // keycap
  if (_regionalIndicator.allMatches(grapheme).length == 2) return true;
  if (!_pictographic.hasMatch(grapheme)) return false;
  // ©, ®, ™ and friends are pictographic but read as text unless they ask
  // for emoji presentation (U+FE0F).
  final first = grapheme.runes.first;
  final textByDefault = first < 0x2000 || (first >= 0x2100 && first < 0x2200);
  return !textByDefault || grapheme.contains('️');
}

/// How many emoji [text] is made of, when it is only emoji (spaces between
/// them allowed) and at most [max] of them; otherwise null. Chat bubbles
/// show such messages large, without a bubble.
int? emojiOnlyCount(String text, {int max = 3}) {
  var count = 0;
  for (final g in text.trim().characters) {
    if (g.trim().isEmpty) continue;
    if (!isEmojiGrapheme(g)) return null;
    if (++count > max) return null;
  }
  return count == 0 ? null : count;
}

/// Whether [text] is exactly one emoji: what a reaction must be.
bool isSingleEmoji(String text) =>
    text.characters.length == 1 && isEmojiGrapheme(text);
