import 'dart:io';

import 'package:airchat/app/desktop/single_instance.dart';
import 'package:flutter_test/flutter_test.dart';

/// A free loopback port for one test.
Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

void main() {
  test('the first instance claims; a second hands over and is told to '
      'exit', () async {
    final port = await _freePort();
    var activated = 0;
    final first = await SingleInstance.claim(
      onActivate: (_) => activated++,
      port: port,
      user: 'asha',
    );
    expect(first, isNotNull);
    expect(first!.isPrimary, isTrue);

    final second = await SingleInstance.claim(
      onActivate: (_) => fail('the second instance must not activate'),
      port: port,
      user: 'asha',
    );
    expect(second, isNull);
    expect(activated, 1);

    // And again: the first keeps answering.
    expect(
      await SingleInstance.claim(onActivate: (_) {}, port: port, user: 'asha'),
      isNull,
    );
    expect(activated, 2);
    await first.close();
  });

  test(
    "another user's instance is left alone, and both keep running",
    () async {
      final port = await _freePort();
      var activated = 0;
      final asha = await SingleInstance.claim(
        onActivate: (_) => activated++,
        port: port,
        user: 'asha',
      );
      final ravi = await SingleInstance.claim(
        onActivate: (_) {},
        port: port,
        user: 'ravi',
      );
      expect(ravi, isNotNull);
      expect(ravi!.isPrimary, isFalse);
      expect(activated, 0);
      await asha!.close();
    },
  );

  test('a port held by something else: carry on without the check', () async {
    final squatter = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    // Accepts and says nothing.
    squatter.listen((_) {});
    final instance = await SingleInstance.claim(
      onActivate: (_) {},
      port: squatter.port,
      user: 'asha',
    );
    expect(instance, isNotNull);
    expect(instance!.isPrimary, isFalse);
    await squatter.close();
  });

  test('a later instance hands its payload over (a share)', () async {
    final port = await _freePort();
    final got = <String?>[];
    final first = await SingleInstance.claim(
      onActivate: got.add,
      port: port,
      user: 'asha',
    );
    final second = await SingleInstance.claim(
      onActivate: (_) => fail('the second instance must not activate'),
      payload: r'share=C:\Temp\AirChat-share-1.json',
      port: port,
      user: 'asha',
    );
    expect(second, isNull);
    await SingleInstance.claim(onActivate: (_) {}, port: port, user: 'asha');
    expect(got, [r'share=C:\Temp\AirChat-share-1.json', null]);
    await first!.close();
  });

  test('a stray line on the port does not activate', () async {
    final port = await _freePort();
    var activated = 0;
    final first = await SingleInstance.claim(
      onActivate: (_) => activated++,
      port: port,
      user: 'asha',
    );
    final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
    s.write('GET / HTTP/1.1\n');
    await s.flush();
    final reply = String.fromCharCodes(await s.first);
    s.destroy();
    expect(reply.trim(), 'busy');
    expect(activated, 0);
    await first!.close();
  });

  test('after the first instance quits, the next one claims', () async {
    final port = await _freePort();
    final first = await SingleInstance.claim(
      onActivate: (_) {},
      port: port,
      user: 'asha',
    );
    await first!.close();
    final next = await SingleInstance.claim(
      onActivate: (_) {},
      port: port,
      user: 'asha',
    );
    expect(next!.isPrimary, isTrue);
    await next.close();
  });
}
