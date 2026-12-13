import 'dart:io';

import 'package:airchat/transport/lan/files/partial_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late PartialStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('airchat_partial_');
    store = PartialStore(p.join(root.path, '.partial'));
  });
  tearDown(() => root.delete(recursive: true));

  Future<PartialFile> create({String peer = 'alice', String id = 'f1'}) =>
      store.create(
        peerId: peer,
        fileId: id,
        fileName: 'photo.jpg',
        fileSize: 300,
        fileType: 'image',
        chunkSize: 100,
        fingerprint: '300:1',
        outPath: p.join(root.path, 'photo.jpg'),
      );

  test('create, then find returns the same transfer', () async {
    await create();
    final found = (await store.find('alice', 'f1'))!;
    expect(found.fileSize, 300);
    expect(found.fingerprint, '300:1');
    expect(found.done, isFalse);
    expect(await store.find('bob', 'f1'), isNull, reason: 'keyed by sender');
    expect(await store.find('alice', 'f2'), isNull);
  });

  test('ids are hashed, never used as paths', () async {
    final partial = await create(id: '../../escape');
    expect(p.isWithin(store.dir, partial.dataPath), isTrue);
    expect(
      p.basename(partial.dataPath),
      matches(RegExp(r'^[0-9a-f]{32}\.part$')),
    );
  });

  test('resumableBytes keeps whole chunks only', () async {
    final partial = await create();
    await File(partial.dataPath).writeAsBytes(List.filled(250, 7));
    expect(await store.resumableBytes(partial), 200);
    expect(await File(partial.dataPath).length(), 200);
  });

  test('markDone leaves a marker without data', () async {
    final partial = await create();
    await File(partial.dataPath).writeAsBytes(List.filled(300, 1));
    await store.markDone(partial);
    final found = (await store.find('alice', 'f1'))!;
    expect(found.done, isTrue);
    expect(await File(partial.dataPath).exists(), isFalse);
  });

  test('an unreadable sidecar is ignored', () async {
    final partial = await create();
    await File(partial.metaPath).writeAsString('{not json');
    expect(await store.find('alice', 'f1'), isNull);
  });

  test('purgeOlderThan removes stale files only', () async {
    final old = await create(id: 'old');
    final fresh = await create(id: 'fresh');
    final past = DateTime.now().subtract(const Duration(days: 8));
    await File(old.dataPath).setLastModified(past);
    await File(old.metaPath).setLastModified(past);
    await store.purgeOlderThan(const Duration(days: 7));
    expect(await store.find('alice', 'old'), isNull);
    expect(await store.find('alice', 'fresh'), isNotNull);
    expect(await File(fresh.dataPath).exists(), isTrue);
  });
}
