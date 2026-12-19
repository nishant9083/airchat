import 'dart:io';

import 'package:airchat/features/share/shared_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('share_'));
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  String file(String name) {
    final f = File(p.join(dir.path, name))..writeAsStringSync('x');
    return f.path;
  }

  bool none(String _) => false;

  test('reads files and text, dropping missing files and bad values', () {
    final photo = file('a.jpg');
    final c = SharedContent.fromMap({
      'files': [photo, p.join(dir.path, 'gone.png'), 42, ''],
      'text': '  hello  ',
    }, isOwnedShareDir: none)!;
    expect(c.files, [photo]);
    expect(c.text, 'hello');
    expect(c.ownedDir, isNull);
  });

  test('nothing usable is null, and its folder is removed', () async {
    final owned = await Directory(p.join(dir.path, 'owned')).create();
    expect(
      SharedContent.fromMap({
        'files': <String>[],
        'text': '   ',
        'dir': owned.path,
      }, isOwnedShareDir: (d) => d == owned.path),
      isNull,
    );
    expect(SharedContent.fromMap('nope', isOwnedShareDir: none), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(owned.existsSync(), isFalse);
  });

  test('long text is cut and the file count is capped', () {
    final paths = [for (var i = 0; i < 120; i++) file('f$i.txt')];
    final c = SharedContent.fromMap({
      'files': paths,
      'text': 'x' * (SharedContent.maxText + 10),
    }, isOwnedShareDir: none)!;
    expect(c.files, hasLength(SharedContent.maxFiles));
    expect(c.text, hasLength(SharedContent.maxText));
  });

  test(
    'a folder not made for shares is never kept, so never deleted',
    () async {
      final c = SharedContent.fromMap({
        'files': [file('a.jpg')],
        'dir': dir.path,
      }, isOwnedShareDir: none)!;
      expect(c.ownedDir, isNull);
      await c.discard();
      expect(dir.existsSync(), isTrue);
    },
  );

  test('discard deletes the folder AirChat made', () async {
    final owned = await Directory(p.join(dir.path, 'copies')).create();
    final f = File(p.join(owned.path, 'a.jpg'))..writeAsStringSync('x');
    final c = SharedContent.fromMap({
      'files': [f.path],
      'dir': owned.path,
    }, isOwnedShareDir: (d) => d == owned.path)!;
    await c.discard();
    expect(owned.existsSync(), isFalse);
  });

  test('splits media from documents and sums them up', () {
    final c = SharedContent(
      files: [file('a.jpg'), file('b.png'), file('c.mp4'), file('d.pdf')],
    );
    expect(c.media.map(p.basename), ['a.jpg', 'b.png', 'c.mp4']);
    expect(c.documents.map(p.basename), ['d.pdf']);
    expect(c.summary, '2 photos, 1 video and 1 file');
    expect(SharedContent(files: [file('e.mov')]).summary, '1 video');
    expect(
      const SharedContent(text: 'https://example.com/x').summary,
      'A link',
    );
    expect(const SharedContent(text: 'see https://a.b').summary, 'Text');
  });
}
