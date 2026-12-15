import 'package:airchat/features/chat/reaction_usage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements ReactionCountStore {
  Map<String, int> counts = {};

  @override
  Map<String, int> read() => counts;

  @override
  void write(Map<String, int> counts) => this.counts = counts;
}

void main() {
  test('defaults until something is used', () {
    expect(quickReactionsFor({}), defaultReactions);
  });

  test('most used first, topped up with defaults', () {
    expect(quickReactionsFor({'🔥': 3, '😂': 5, '🦄': 1}), [
      '😂',
      '🔥',
      '🦄',
      '👍',
      '❤️',
      '😮',
    ]);
  });

  test('ties keep the default order', () {
    expect(quickReactionsFor({'🙏': 1, '👍': 1}).take(2), ['👍', '🙏']);
  });

  test('record counts uses and updates the bar', () {
    final store = _MemoryStore();
    final container = ProviderContainer(
      overrides: [reactionCountStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    final usage = container.read(reactionUsageProvider.notifier);
    usage
      ..record('🔥')
      ..record('🔥');
    expect(store.counts, {'🔥': 2});
    expect(container.read(reactionUsageProvider).first, '🔥');
  });
}
