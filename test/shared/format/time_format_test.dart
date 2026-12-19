import 'package:airchat/shared/format/time_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A Sunday.
  final now = DateTime(2026, 12, 13, 18);

  test('daysAgo counts calendar days, not 24-hour spans', () {
    expect(daysAgo(DateTime(2026, 12, 13, 0, 1), now: now), 0);
    expect(daysAgo(DateTime(2026, 12, 12, 23, 59), now: now), 1);
    expect(daysAgo(DateTime(2026, 12, 6), now: now), 7);
  });

  test('list times', () {
    expect(formatListTime(DateTime(2026, 12, 13, 9, 5), now: now), '9:05 AM');
    expect(formatListTime(DateTime(2026, 12, 12, 22), now: now), 'Yesterday');
    expect(formatListTime(DateTime(2026, 12, 9), now: now), 'Wed');
    expect(formatListTime(DateTime(2026, 12, 1), now: now), '1/12/2026');
  });

  test('day separators', () {
    expect(formatDaySeparator(DateTime(2026, 12, 13), now: now), 'Today');
    expect(formatDaySeparator(DateTime(2026, 12, 12), now: now), 'Yesterday');
    expect(formatDaySeparator(DateTime(2026, 12, 8), now: now), 'Tuesday');
    expect(formatDaySeparator(DateTime(2026, 3, 4), now: now), '4 March');
    expect(
      formatDaySeparator(DateTime(2025, 12, 31), now: now),
      '31 December 2025',
    );
  });

  test('12-hour clock', () {
    expect(formatClock(DateTime(2026, 12, 13, 0, 5)), '12:05 AM');
    expect(formatClock(DateTime(2026, 12, 13, 9, 5)), '9:05 AM');
    expect(formatClock(DateTime(2026, 12, 13, 12)), '12:00 PM');
    expect(formatClock(DateTime(2026, 12, 13, 23, 59)), '11:59 PM');
  });

  test('times are shown in the local time zone', () {
    final instant = DateTime.utc(2026, 12, 13, 8, 30);
    expect(formatClock(instant), formatClock(instant.toLocal()));
    final local = instant.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    expect(formatClock(instant), startsWith('$hour:$minute '));
  });

  test('lengths of time like a clock', () {
    expect(formatDuration(Duration.zero), '0:00');
    expect(formatDuration(const Duration(seconds: 42)), '0:42');
    expect(formatDuration(const Duration(minutes: 12, seconds: 5)), '12:05');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 5)),
      '1:02:05',
    );
    expect(formatDuration(const Duration(seconds: -3)), '0:00');
  });

  test('lengths of time in words', () {
    expect(formatSpan(Duration.zero), '1 sec');
    expect(formatSpan(const Duration(seconds: 45)), '45 sec');
    expect(formatSpan(const Duration(minutes: 3)), '3 min');
    expect(formatSpan(const Duration(minutes: 3, seconds: 20)), '3 min 20 sec');
    expect(
      formatSpan(const Duration(minutes: 3, seconds: 20), seconds: false),
      '3 min',
    );
    expect(formatSpan(const Duration(hours: 1, minutes: 5)), '1 hr 5 min');
    expect(formatSpan(const Duration(hours: 2, seconds: 9)), '2 hr');
  });

  test('stored call lengths are read back', () {
    expect(parseDuration('01:05'), const Duration(minutes: 1, seconds: 5));
    expect(parseDuration('75:10'), const Duration(minutes: 75, seconds: 10));
    expect(
      parseDuration('1:02:05'),
      const Duration(hours: 1, minutes: 2, seconds: 5),
    );
    expect(parseDuration('soon'), isNull);
    expect(parseDuration('1:x'), isNull);
    expect(parseDuration('5'), isNull);
  });

  test('last seen', () {
    expect(
      formatLastSeen(DateTime(2026, 12, 13, 14, 5), now: now),
      'Last seen today at 2:05 PM',
    );
    expect(
      formatLastSeen(DateTime(2026, 12, 12, 9, 30), now: now),
      'Last seen yesterday at 9:30 AM',
    );
    expect(
      formatLastSeen(DateTime(2026, 11, 2), now: now),
      'Last seen 2/11/2026',
    );
  });

  test('byte sizes', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1023), '1023 B');
    expect(formatBytes(1536), '1.5 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3.0 GB');
  });
}
