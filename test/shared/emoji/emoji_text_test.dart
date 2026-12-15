import 'package:airchat/shared/emoji/emoji_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isEmojiGrapheme', () {
    test('emoji of every shape', () {
      for (final e in [
        '😀',
        '❤️',
        '👍🏽',
        '👨‍👩‍👧',
        '🇮🇳',
        '1️⃣',
        '#️⃣',
        '🏳️‍🌈',
        '©️',
      ]) {
        expect(isEmojiGrapheme(e), isTrue, reason: e);
      }
    });

    test('text is not', () {
      for (final t in ['a', '1', '#', '©', '™', ' ', '', '中']) {
        expect(isEmojiGrapheme(t), isFalse, reason: t);
      }
    });
  });

  group('emojiOnlyCount', () {
    test('counts up to three emoji, spaces allowed', () {
      expect(emojiOnlyCount('😀'), 1);
      expect(emojiOnlyCount(' 😀😀 '), 2);
      expect(emojiOnlyCount('😀 🇮🇳 👨‍👩‍👧'), 3);
    });

    test('null for text, too many, or nothing', () {
      expect(emojiOnlyCount('hi 😀'), isNull);
      expect(emojiOnlyCount('😀😀😀😀'), isNull);
      expect(emojiOnlyCount('   '), isNull);
      expect(emojiOnlyCount(''), isNull);
      expect(emojiOnlyCount('©'), isNull);
    });
  });

  test('isSingleEmoji', () {
    expect(isSingleEmoji('👍🏿'), isTrue);
    expect(isSingleEmoji('👍👍'), isFalse);
    expect(isSingleEmoji('x'), isFalse);
  });
}
