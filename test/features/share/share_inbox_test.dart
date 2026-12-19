import 'dart:convert';
import 'dart:io';

import 'package:airchat/features/share/share_inbox.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late ShareInbox inbox;
  const channel = MethodChannel('airchat/share-test');

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('inbox_');
    inbox = ShareInbox(channel: channel, android: false, tempDir: temp.path);
  });
  tearDown(() async {
    await inbox.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('finds --share= among the launch arguments', () {
    expect(
      ShareInbox.shareArgument(['--x', '--share=C:/t/a.json']),
      'C:/t/a.json',
    );
    expect(ShareInbox.shareArgument(['--x']), isNull);
  });

  test('reads a share file from the runner, then deletes it', () async {
    final photo = File(p.join(temp.path, 'a.jpg'))..writeAsStringSync('x');
    final json = File(p.join(temp.path, 'AirChat-share-123.json'))
      ..writeAsStringSync(
        jsonEncode({
          'files': [photo.path],
          'text': 'hi',
        }),
      );
    await inbox.addFromFile(json.path);
    expect(json.existsSync(), isFalse);
    final c = inbox.next()!;
    expect(c.files, [photo.path]);
    expect(c.text, 'hi');
    expect(inbox.hasPending, isFalse);
  });

  test('ignores files that are not share files from the temp folder', () async {
    final elsewhere = await Directory(p.join(temp.path, 'sub')).create();
    final wrongPlace = File(p.join(elsewhere.path, 'AirChat-share-1.json'))
      ..writeAsStringSync(jsonEncode({'text': 'hi'}));
    final wrongName = File(p.join(temp.path, 'other.json'))
      ..writeAsStringSync(jsonEncode({'text': 'hi'}));
    await inbox.addFromFile(wrongPlace.path);
    await inbox.addFromFile(wrongName.path);
    await inbox.addFromFile(
      p.join(temp.path, 'sub', '..', 'sub', 'AirChat-share-2.json'),
    );
    expect(inbox.hasPending, isFalse);
    // Not ours to delete.
    expect(wrongPlace.existsSync(), isTrue);
    expect(wrongName.existsSync(), isTrue);
  });

  test('keeps only folders made for shares as deletable', () async {
    final owned = await Directory(
      p.join(temp.path, 'AirChat-share-77'),
    ).create();
    final photo = File(p.join(owned.path, 'a.jpg'))..writeAsStringSync('x');
    Future<String?> ownedOf(String dir) async {
      final json = File(p.join(temp.path, 'AirChat-share-9.json'))
        ..writeAsStringSync(
          jsonEncode({
            'files': [photo.path],
            'dir': dir,
          }),
        );
      await inbox.addFromFile(json.path);
      return inbox.next()!.ownedDir;
    }

    expect(await ownedOf(owned.path), owned.path);
    expect(await ownedOf(temp.path), isNull);
    expect(await ownedOf(p.join(owned.path, '..')), isNull);
  });

  test(
    'Android: an owned folder must sit directly in the shares folder',
    () async {
      final shares = await Directory(p.join(temp.path, 'shared')).create();
      inbox.androidShareDirForTest = shares.path;
      final copy = await Directory(
        p.join(shares.path, '0f8fad5b-d9cb-469f-a165-70867728950e'),
      ).create();
      final photo = File(p.join(copy.path, 'a.jpg'))..writeAsStringSync('x');
      Future<String?> ownedOf(String dir) async {
        final json = File(p.join(temp.path, 'AirChat-share-5.json'))
          ..writeAsStringSync(
            jsonEncode({
              'files': [photo.path],
              'dir': dir,
            }),
          );
        await inbox.addFromFile(json.path);
        return inbox.next()!.ownedDir;
      }

      expect(await ownedOf(copy.path), copy.path);
      // `shared/..` is the cache itself: never.
      expect(await ownedOf(p.join(shares.path, '..')), isNull);
      expect(await ownedOf(shares.path), isNull);
    },
  );

  test('Android: collects pending shares when the platform says so', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final photo = File(p.join(temp.path, 'a.jpg'))..writeAsStringSync('x');
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takePending');
      calls++;
      return [
        {
          'files': [photo.path],
        },
        {'text': 'https://example.com'},
        {'error': 'permission denied'},
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final android = ShareInbox(
      channel: channel,
      android: true,
      tempDir: temp.path,
    );
    addTearDown(android.dispose);
    var arrived = 0;
    android.arrived.listen((_) => arrived++);
    final failures = <String>[];
    android.failed.listen(failures.add);
    await android.collectForTest();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    expect(android.next()!.files, [photo.path]);
    expect(android.next()!.isLink, isTrue);
    expect(arrived, 2);
    expect(failures, ['permission denied']);
    expect(android.hasPending, isFalse);
  });
}
