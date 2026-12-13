import 'package:airchat/features/qr/contact_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final key = List<int>.generate(32, (i) => i * 7 % 256);
  final code = ContactCode(
    userId: 'u-1',
    name: 'Ananya & co',
    hosts: const ['192.168.1.20', 'fe80::1'],
    port: 40402,
    publicKey: key,
  );

  test('round-trips through its text form', () {
    final text = code.encode();
    expect(text, startsWith('airchat:1?'));
    expect(text, isNot(contains('=&')), reason: 'no base64 padding');
    final back = ContactCode.tryParse(text)!;
    expect(back.userId, 'u-1');
    expect(back.name, 'Ananya & co');
    expect(back.hosts, ['192.168.1.20', 'fe80::1']);
    expect(back.port, 40402);
    expect(back.publicKey, key);
  });

  test('a code without addresses still parses (verify only)', () {
    final noHosts = ContactCode(
      userId: 'u',
      name: 'n',
      hosts: const [],
      port: 1,
      publicKey: key,
    );
    expect(ContactCode.tryParse(noHosts.encode())!.hosts, isEmpty);
  });

  String withField(String field, String value) {
    final uri = Uri.parse(code.encode().replaceFirst('airchat:1?', 'x:?'));
    final q = Map.of(uri.queryParameters)..[field] = value;
    return 'airchat:1?${Uri(queryParameters: q).query}';
  }

  test('rejects anything that is not a valid AirChat code', () {
    for (final raw in [
      'https://example.com',
      'airchat:2?id=a',
      code.encode().replaceFirst('airchat:1', 'airchat:0'),
      withField('id', ''),
      withField('id', 'x' * 129),
      withField('n', '  '),
      withField('p', '0'),
      withField('p', '70000'),
      withField('p', 'abc'),
      withField('h', 'evil.example.com'),
      withField('h', List.filled(9, '10.0.0.1').join(',')),
      withField('k', 'AAAA'),
      withField('k', '!!!'),
      'airchat:1?${'a' * 3000}',
    ]) {
      expect(ContactCode.tryParse(raw), isNull, reason: raw);
    }
  });
}
