import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/storage/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('secret_store_');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('a deleted secret is gone from the file, not just hidden', () async {
    const secret = 'c2VjcmV0LXNlZWQtdGhhdC1tdXN0LWJlLWdvbmU=';
    final box = await Hive.openBox<dynamic>('settings');
    final store = BoxSecretStore(box);
    await box.put('userId', 'u1');
    await store.write('identitySeed', secret);
    final file = File('${dir.path}/settings.hive');
    expect(await file.readAsString(encoding: latin1), contains(secret));

    await store.delete('identitySeed');
    expect(await store.read('identitySeed'), isNull);
    expect(box.get('userId'), 'u1');
    expect(await file.readAsString(encoding: latin1), isNot(contains(secret)));
  });
}
