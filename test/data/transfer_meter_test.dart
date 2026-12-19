import 'package:airchat/data/transfer_meter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late TransferMeter meter;

  setUp(() {
    now = DateTime(2026, 12, 13, 10);
    meter = TransferMeter(clock: () => now);
  });

  tearDown(() => meter.dispose());

  void at(int ms, double progress, {int total = 10000000}) {
    now = DateTime(2026, 12, 13, 10).add(Duration(milliseconds: ms));
    meter.update('f', progress, total);
  }

  test('no rate from a single sample', () {
    at(0, 0.1);
    expect(meter.rateOf('f'), isNull);
  });

  test('steady transfer: rate and time left', () {
    // 1 MB every second of a 10 MB file.
    for (var i = 0; i <= 3; i++) {
      at(i * 1000, i / 10);
    }
    final rate = meter.rateOf('f')!;
    expect(rate.bytesPerSecond, closeTo(1000000, 1));
    expect(rate.remaining, const Duration(seconds: 7));
  });

  test('time left waits for the warm-up', () {
    at(0, 0);
    at(500, 0.05);
    expect(meter.rateOf('f')!.remaining, isNull);
    at(1000, 0.1);
    expect(meter.rateOf('f')!.remaining, isNotNull);
  });

  test('the average smooths a sudden jump', () {
    at(0, 0);
    at(1000, 0.1); // 1 MB/s
    at(2000, 0.5); // 4 MB/s for one second
    final rate = meter.rateOf('f')!.bytesPerSecond;
    expect(rate, greaterThan(1000000));
    expect(rate, lessThan(4000000));
  });

  test('a resume from an earlier offset starts over', () {
    at(0, 0.5);
    at(1000, 0.6);
    expect(meter.rateOf('f'), isNotNull);
    at(2000, 0.2);
    // Sample reset; the old rate is kept until the next sample.
    at(3000, 0.3);
    expect(meter.rateOf('f')!.bytesPerSecond, closeTo(1000000, 1));
  });

  test('end forgets the transfer and reports the change', () async {
    final changes = <String>[];
    final sub = meter.changes.listen(changes.add);
    at(0, 0);
    at(1000, 0.1);
    meter.end('f');
    await Future<void>.delayed(Duration.zero);
    expect(meter.rateOf('f'), isNull);
    expect(changes, ['f', 'f']);
    await sub.cancel();
  });

  test('describeRate', () {
    expect(
      describeRate(const TransferRate(bytesPerSecond: 1536, remaining: null)),
      '1.5 KB/s',
    );
    expect(
      describeRate(
        const TransferRate(
          bytesPerSecond: 2 * 1024 * 1024,
          remaining: Duration(seconds: 12),
        ),
      ),
      '2.0 MB/s · 12 sec left',
    );
    expect(
      describeRate(
        const TransferRate(
          bytesPerSecond: 1024,
          remaining: Duration(minutes: 75),
        ),
      ),
      '1.0 KB/s · 1 hr 15 min left',
    );
  });
}
