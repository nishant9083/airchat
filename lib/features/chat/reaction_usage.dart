import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

/// The reactions offered before the user has picked any.
const defaultReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// How many reactions the quick bar shows.
const quickReactionCount = 6;

/// Where reaction counts are kept: the settings box, or memory when it isn't
/// open (tests).
abstract interface class ReactionCountStore {
  Map<String, int> read();
  void write(Map<String, int> counts);
}

class _SettingsReactionCountStore implements ReactionCountStore {
  Map<String, int> _memory = const {};

  @override
  Map<String, int> read() {
    if (!Hive.isBoxOpen(HiveBoxes.settings)) return _memory;
    final stored = HiveBoxes.settingsBox.get(SettingsKeys.reactionCounts);
    if (stored is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in stored.entries)
        if (key is String && value is int) key: value,
    };
  }

  @override
  void write(Map<String, int> counts) {
    if (!Hive.isBoxOpen(HiveBoxes.settings)) {
      _memory = counts;
      return;
    }
    HiveBoxes.settingsBox.put(SettingsKeys.reactionCounts, counts);
  }
}

final reactionCountStoreProvider = Provider<ReactionCountStore>(
  (ref) => _SettingsReactionCountStore(),
);

/// The quick-reaction bar's emoji: the ones this user reacts with most,
/// topped up with [defaultReactions].
class ReactionUsage extends Notifier<List<String>> {
  /// Kept small: only the top few are ever shown.
  static const _maxTracked = 24;

  @override
  List<String> build() =>
      quickReactionsFor(ref.read(reactionCountStoreProvider).read());

  /// Counts one use of [emoji].
  void record(String emoji) {
    final store = ref.read(reactionCountStoreProvider);
    final counts = {...store.read()};
    counts[emoji] = (counts[emoji] ?? 0) + 1;
    if (counts.length > _maxTracked) {
      final keep = _ranked(counts).take(_maxTracked).toSet();
      counts.removeWhere((key, _) => !keep.contains(key));
    }
    store.write(counts);
    state = quickReactionsFor(counts);
  }
}

final reactionUsageProvider = NotifierProvider<ReactionUsage, List<String>>(
  ReactionUsage.new,
);

/// Most used first; ties keep the default order, then the emoji's text, so
/// the bar doesn't shuffle.
List<String> _ranked(Map<String, int> counts) {
  int rank(String e) {
    final i = defaultReactions.indexOf(e);
    return i < 0 ? defaultReactions.length : i;
  }

  return counts.keys.toList()..sort((a, b) {
    final byCount = counts[b]!.compareTo(counts[a]!);
    if (byCount != 0) return byCount;
    final byDefault = rank(a).compareTo(rank(b));
    return byDefault != 0 ? byDefault : a.compareTo(b);
  });
}

/// The [quickReactionCount] emoji for the bar, given use counts.
List<String> quickReactionsFor(Map<String, int> counts) {
  final result = <String>[];
  for (final e in [..._ranked(counts), ...defaultReactions]) {
    if (result.length == quickReactionCount) break;
    if (!result.contains(e)) result.add(e);
  }
  return result;
}
