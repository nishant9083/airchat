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
    expect(formatListTime(DateTime(2026, 12, 13, 9, 5), now: now), '09:05');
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

  test('last seen', () {
    expect(
      formatLastSeen(DateTime(2026, 12, 13, 14, 5), now: now),
      'Last seen today at 14:05',
    );
    expect(
      formatLastSeen(DateTime(2026, 12, 12, 9, 30), now: now),
      'Last seen yesterday at 09:30',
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
