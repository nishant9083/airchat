/// Dates and sizes as shown in the UI. English only until localisation
/// (M3 step 7).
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
  final current = now ?? DateTime.now();
  final month = _months[t.month - 1];
  return t.year == current.year ? month : '$month ${t.year}';
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Whole calendar days from [t] to [now] (0 = same day, 1 = yesterday).
int daysAgo(DateTime t, {DateTime? now}) =>
    _day(now ?? DateTime.now()).difference(_day(t)).inDays;

bool isSameDay(DateTime a, DateTime b) => _day(a) == _day(b);

/// `14:05`
String formatClock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// For lists: `14:05` today, `Yesterday`, `Mon` this week, else `3/12/2026`.
String formatListTime(DateTime t, {DateTime? now}) {
  final days = daysAgo(t, now: now);
  if (days <= 0) return formatClock(t);
  if (days == 1) return 'Yesterday';
  if (days < 7) return _weekdays[t.weekday - 1].substring(0, 3);
  return '${t.day}/${t.month}/${t.year}';
}

/// For the separator between days in a chat: `Today`, `Yesterday`,
/// `Monday` this week, `3 December` this year, else `3 December 2025`.
String formatDaySeparator(DateTime t, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final days = daysAgo(t, now: reference);
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return _weekdays[t.weekday - 1];
  final date = '${t.day} ${_months[t.month - 1]}';
  return t.year == reference.year ? date : '$date ${t.year}';
}

/// `Last seen today at 14:05`, `Last seen yesterday at 09:30`,
/// `Last seen 3/12/2026`.
String formatLastSeen(DateTime t, {DateTime? now}) {
  final days = daysAgo(t, now: now);
  if (days <= 0) return 'Last seen today at ${formatClock(t)}';
  if (days == 1) return 'Last seen yesterday at ${formatClock(t)}';
  return 'Last seen ${t.day}/${t.month}/${t.year}';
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
