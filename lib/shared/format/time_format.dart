/// Dates, times, lengths of time and sizes as shown in the UI. English
/// only until localisation (M3 step 7).
///
/// Times of day use the 12-hour clock (`2:05 PM`). Every time is shown in
/// the device's current time zone: messages are stored as instants, and
/// each formatter converts to local time first, so travelling to another
/// zone shows the same message at the local hour there.
library;

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// "December 2026", or just "December" in the current year.
String formatMonth(DateTime t, {DateTime? now}) {
  t = t.toLocal();
  final current = now ?? DateTime.now();
  final month = _months[t.month - 1];
  return t.year == current.year ? month : '$month ${t.year}';
}

DateTime _day(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// Whole calendar days from [t] to [now] (0 = same day, 1 = yesterday).
int daysAgo(DateTime t, {DateTime? now}) =>
    _day(now ?? DateTime.now()).difference(_day(t)).inDays;

bool isSameDay(DateTime a, DateTime b) => _day(a) == _day(b);

/// `2:05 PM`, `12:30 AM` (12-hour clock, local time).
String formatClock(DateTime t) {
  final local = t.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final period = local.hour < 12 ? 'AM' : 'PM';
  return '$hour:${_two(local.minute)} $period';
}

/// For lists: `2:05 PM` today, `Yesterday`, `Mon` this week, else
/// `3/12/2026`.
String formatListTime(DateTime t, {DateTime? now}) {
  t = t.toLocal();
  final days = daysAgo(t, now: now);
  if (days <= 0) return formatClock(t);
  if (days == 1) return 'Yesterday';
  if (days < 7) return _weekdays[t.weekday - 1].substring(0, 3);
  return '${t.day}/${t.month}/${t.year}';
}

/// For the separator between days in a chat: `Today`, `Yesterday`,
/// `Monday` this week, `3 December` this year, else `3 December 2025`.
String formatDaySeparator(DateTime t, {DateTime? now}) {
  t = t.toLocal();
  final reference = now ?? DateTime.now();
  final days = daysAgo(t, now: reference);
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return _weekdays[t.weekday - 1];
  final date = '${t.day} ${_months[t.month - 1]}';
  return t.year == reference.year ? date : '$date ${t.year}';
}

/// `Last seen today at 2:05 PM`, `Last seen yesterday at 9:30 AM`,
/// `Last seen 3/12/2026`.
String formatLastSeen(DateTime t, {DateTime? now}) {
  t = t.toLocal();
  final days = daysAgo(t, now: now);
  if (days <= 0) return 'Last seen today at ${formatClock(t)}';
  if (days == 1) return 'Last seen yesterday at ${formatClock(t)}';
  return 'Last seen ${t.day}/${t.month}/${t.year}';
}

/// A running time or a media length, like a clock: `0:42`, `12:05`,
/// `1:02:05`. For timers, seek bars and video lengths.
String formatDuration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final s = _two(d.inSeconds.remainder(60));
  if (d.inHours > 0) {
    return '${d.inHours}:${_two(d.inMinutes.remainder(60))}:$s';
  }
  return '${d.inMinutes}:$s';
}

/// An amount of time in words: `45 sec`, `3 min 20 sec`, `1 hr 5 min`,
/// `2 hr`. Without [seconds], seconds are only shown under a minute
/// (`3 min`), for estimates. Never says `0 sec`: anything shorter than a
/// second is `1 sec`.
String formatSpan(Duration d, {bool seconds = true}) {
  final total = d.inSeconds < 1 ? 1 : d.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total ~/ 60) % 60;
  final secs = total % 60;
  if (hours > 0) return minutes > 0 ? '$hours hr $minutes min' : '$hours hr';
  if (minutes > 0) {
    return seconds && secs > 0 ? '$minutes min $secs sec' : '$minutes min';
  }
  return '$secs sec';
}

/// Reads a length written as `m:ss`, `mm:ss` or `h:mm:ss` (how call
/// lengths are stored). Null if it isn't one.
Duration? parseDuration(String text) {
  final parts = text.trim().split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final numbers = parts.map(int.tryParse).toList();
  if (numbers.any((n) => n == null || n < 0)) return null;
  final [...rest, s] = numbers.cast<int>();
  final m = rest.last;
  final h = rest.length == 2 ? rest.first : 0;
  return Duration(hours: h, minutes: m, seconds: s);
}

/// `512 B`, `1.5 KB`, `12.3 MB`, `1.2 GB`.
String formatBytes(int bytes) {
  const units = ['KB', 'MB', 'GB', 'TB'];
  if (bytes < 1024) return '$bytes B';
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}
