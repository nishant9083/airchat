import 'dart:io';

import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/core/storage/media_library.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('airchat/media');
  late Directory root;
  late List<List<String>> scanned;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('airchat_media_');
    scanned = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map;
          if (call.method == 'scan') {
            scanned.add((args['paths'] as List).cast<String>());
          }
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  MediaLibrary library({required bool android}) =>
      MediaLibrary(root: () async => root.path, android: android);

  bool hidden(MediaFolder f, {bool sent = false}) =>
      File(p.join(root.path, f.path(sent: sent), '.nomedia')).existsSync();

  test('Android: sent copies, stickers and voice notes are hidden; '
      'received photos and videos follow the setting', () async {
    final media = library(android: true);
    await media.prepare(visible: true);
    for (final f in MediaFolder.values) {
      expect(hidden(f, sent: true), isTrue, reason: '${f.name}/Sent');
    }
    expect(hidden(MediaFolder.stickers), isTrue);
    expect(hidden(MediaFolder.voiceNotes), isTrue);
    expect(hidden(MediaFolder.images), isFalse);
    expect(hidden(MediaFolder.video), isFalse);
    expect(hidden(MediaFolder.documents), isFalse);

    await media.prepare(visible: false);
    expect(hidden(MediaFolder.images), isTrue);
    expect(hidden(MediaFolder.video), isTrue);
    expect(hidden(MediaFolder.audio), isFalse);
  });

  test('turning it off hides from then on; turning it back on shows '
      'everything again', () async {
    final media = library(android: true);
    await media.prepare(visible: true);
    final photo = File(p.join(root.path, MediaFolder.images.path(), 'a.jpg'))
      ..writeAsBytesSync([1]);
    final video = File(p.join(root.path, MediaFolder.video.path(), 'v.mp4'))
      ..writeAsBytesSync([1]);
    // Sent copies are hidden anyway and left alone.
    File(
      p.join(root.path, MediaFolder.images.path(sent: true), 's.jpg'),
    ).writeAsBytesSync([1]);

    await media.prepare(visible: false, rescan: true);
    expect(hidden(MediaFolder.images), isTrue);
    expect(scanned, isEmpty, reason: 'off touches nothing already shown');

    await media.prepare(visible: true, rescan: true);
    expect(hidden(MediaFolder.images), isFalse);
    expect(scanned.single, unorderedEquals([photo.path, video.path]));

    // Starting up (no change) scans nothing.
    await media.prepare(visible: true);
    expect(scanned, hasLength(1));
  });

  test(
    'received photos are scanned only when visible; documents never',
    () async {
      final media = library(android: true);
      await media.received('/m/a.jpg', kind: 'image', visible: true);
      await media.received('/m/b.mp4', kind: 'video', visible: false);
      await media.received('/m/c.pdf', kind: 'file', visible: true);
      await media.received('/m/s.webp', kind: 'sticker', visible: true);
      expect(scanned, [
        ['/m/a.jpg'],
      ]);
    },
  );

  test('desktop: folders only, no .nomedia, nothing scanned', () async {
    final media = library(android: false);
    await media.prepare(visible: false, rescan: true);
    for (final f in MediaFolder.values) {
      expect(Directory(p.join(root.path, f.path())).existsSync(), isTrue);
      expect(hidden(f, sent: true), isFalse);
    }
    await media.received('/m/a.jpg', kind: 'image', visible: true);
    expect(scanned, isEmpty);
  });
}
