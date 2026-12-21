import 'package:flutter/foundation.dart';

/// What a [ConnectionLogEntry] is about.
enum ConnectionEvent {
  /// A connection completed its handshake.
  connected,

  /// An established connection closed.
  dropped,

  /// A connection attempt failed, or a handshake didn't complete.
  failed,

  /// This device's network changed.
  network,

  /// This device's server: started, failed, checked, repaired.
  server,
}

/// One line of the [ConnectionLog].
@immutable
class ConnectionLogEntry {
  const ConnectionLogEntry({
    required this.at,
    required this.event,
    required this.text,
    this.peerId,
    this.repeat = 1,
  });

  final DateTime at;
  final ConnectionEvent event;
  final String text;

  /// The peer it is about, when known.
  final String? peerId;

  /// How many times it happened in a row (retries); [at] is the latest.
  final int repeat;

  String format() {
    String two(int n) => n.toString().padLeft(2, '0');
    final time =
        '${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
    final times = repeat > 1 ? ' (×$repeat)' : '';
    return '$time  ${event.name.padRight(9)} $text$times';
  }

  @override
  String toString() => format();
}

/// The recent connection events of this run, for the user to read or send
/// along with a problem report: why a device didn't connect, when the
/// network changed, whether this device could receive connections.
///
/// Kept in memory, newest last, at most [capacity] entries. See
/// docs/transport/overview.md#connection-log.
class ConnectionLog {
  ConnectionLog({this.capacity = 300, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final int capacity;
  final DateTime Function() _clock;

  /// How far back [add] looks for the same event.
  static const int repeatWindow = 20;

  /// The entries, oldest first.
  final ValueNotifier<List<ConnectionLogEntry>> entries = ValueNotifier(
    const [],
  );

  /// Adds an entry. The same event repeated among the last
  /// [repeatWindow] entries (a retry failing the same way) is moved to the
  /// end and counted instead of added again.
  void add(ConnectionEvent event, String text, {String? peerId}) {
    final list = [...entries.value];
    var repeat = 1;
    for (
      var i = list.length - 1;
      i >= 0 && i >= list.length - repeatWindow;
      i--
    ) {
      final e = list[i];
      if (e.event == event && e.text == text && e.peerId == peerId) {
        repeat = e.repeat + 1;
        list.removeAt(i);
        break;
      }
    }
    list.add(
      ConnectionLogEntry(
        at: _clock(),
        event: event,
        text: text,
        peerId: peerId,
        repeat: repeat,
      ),
    );
    entries.value = List.unmodifiable(
      list.length > capacity ? list.sublist(list.length - capacity) : list,
    );
  }

  /// The latest entries about [peerId], newest first.
  List<ConnectionLogEntry> forPeer(String peerId, {int limit = 5}) => entries
      .value
      .reversed
      .where((e) => e.peerId == peerId)
      .take(limit)
      .toList();

  /// Every entry as text, one per line, oldest first.
  String export() => entries.value.map((e) => e.format()).join('\n');

  void clear() => entries.value = const [];
}
