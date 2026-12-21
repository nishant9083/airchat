import 'package:airchat/transport/lan/discovery/address_range.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CIDR blocks leave out the network and broadcast addresses', () {
    final r = AddressRange.parse('10.20.1.77/22');
    expect(r.label, '10.20.0.0/22');
    expect(r.length, 1022);
    expect(r.hosts.first, '10.20.0.1');
    expect(r.hosts.last, '10.20.3.254');
    expect(AddressRange.parse('10.0.0.5/32').hosts, ['10.0.0.5']);
    expect(AddressRange.parse('10.0.0.4/31').length, 2);
  });

  test('first-last ranges, short last octet, and /24 shorthands', () {
    expect(AddressRange.parse('10.20.1.10-10.20.2.5').length, 252);
    final short = AddressRange.parse('10.20.1.10-200');
    expect(
      (short.hosts.first, short.hosts.last),
      ('10.20.1.10', '10.20.1.200'),
    );
    for (final s in ['10.20.1', '10.20.1.*', '10.20.1.x', ' 10.20.1 ']) {
      final r = AddressRange.parse(s);
      expect((r.label, r.length), ('10.20.1.0/24', 254), reason: s);
    }
    expect(AddressRange.parse('192.168.1.30').hosts, ['192.168.1.30']);
  });

  test('ranges larger than a /22 and nonsense are refused', () {
    for (final bad in [
      '10.0.0.0/8',
      '10.0.0.0/21',
      '10.20.0.0-10.20.8.0',
      '10.20.1.200-10',
      '',
      'hello',
      '10.20.300.1',
      '10.20.1.0/33',
      '10.20.1.1-300',
    ]) {
      expect(() => AddressRange.parse(bad), throwsFormatException, reason: bad);
    }
  });

  test('block24 and contains', () {
    final b = AddressRange.block24('192.168.1.30')!;
    expect(b, AddressRange.parse('192.168.1.0/24'));
    expect(b.contains('192.168.1.254'), isTrue);
    expect(b.contains('192.168.2.1'), isFalse);
    expect(AddressRange.block24('fe80::1'), isNull);
  });
}
