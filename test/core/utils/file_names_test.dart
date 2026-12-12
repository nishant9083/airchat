import 'dart:io';

import 'package:airchat/core/utils/file_names.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('sanitizeFileName', () {
    test('keeps ordinary names unchanged', () {
      expect(sanitizeFileName('holiday photo.jpg'), 'holiday photo.jpg');
      expect(sanitizeFileName('résumé_v2.pdf'), 'résumé_v2.pdf');
    });

    test('drops directory components (path traversal)', () {
      expect(sanitizeFileName('../../etc/passwd'), 'passwd');
      expect(sanitizeFileName(r'..\..\Windows\evil.exe'), 'evil.exe');
      expect(sanitizeFileName('/abs/path/x.txt'), 'x.txt');
      expect(sanitizeFileName(r'C:\Users\x\y.txt'), 'y.txt');
    });

    test('never returns dot names or hidden files', () {
      expect(sanitizeFileName('..'), 'file');
      expect(sanitizeFileName('.'), 'file');
      expect(sanitizeFileName('.bashrc'), 'bashrc');
      expect(sanitizeFileName('name. . '), 'name');
    });

    test('replaces characters illegal on Windows', () {
      expect(sanitizeFileName('a<b>c:d"e|f?g*h.txt'), 'a_b_c_d_e_f_g_h.txt');
      expect(sanitizeFileName('tab\there.txt'), 'tab_here.txt');
    });

    test('avoids Windows reserved device names', () {
      expect(sanitizeFileName('CON'), '_CON');
      expect(sanitizeFileName('com1.txt'), '_com1.txt');
      expect(sanitizeFileName('console.txt'), 'console.txt');
    });

    test('caps length but keeps the extension', () {
      final result = sanitizeFileName('${'a' * 500}.mp4');
      expect(result.length, lessThanOrEqualTo(120));
      expect(result, endsWith('.mp4'));
    });

    test('uses the fallback for null or empty input', () {
      expect(sanitizeFileName(null), 'file');
      expect(sanitizeFileName('', fallback: 'x'), 'x');
      expect(sanitizeFileName('///'), 'file');
    });
  });

  group('uniqueFilePath', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('airchat_'));
    tearDown(() => dir.delete(recursive: true));

    test('returns the plain name when free', () async {
      expect(
        await uniqueFilePath(dir.path, 'a.txt'),
        p.join(dir.path, 'a.txt'),
      );
    });

    test('numbers duplicates before the extension', () async {
      await File(p.join(dir.path, 'a.txt')).create();
      await File(p.join(dir.path, 'a (1).txt')).create();
      expect(
        await uniqueFilePath(dir.path, 'a.txt'),
        p.join(dir.path, 'a (2).txt'),
      );
    });

    test('result stays inside the directory for hostile names', () async {
      final path = await uniqueFilePath(dir.path, '../../escape.txt');
      expect(p.isWithin(dir.path, path), isTrue);
    });
  });

  group('fileKindFromPath', () {
    test('classifies by extension, case-insensitively', () {
      expect(fileKindFromPath('a/b/photo.JPG'), FileKind.image);
      expect(fileKindFromPath('clip.mkv'), FileKind.video);
      expect(fileKindFromPath('note.opus'), FileKind.audio);
      expect(fileKindFromPath('doc.pdf'), FileKind.file);
      expect(fileKindFromPath('noext'), FileKind.file);
    });
  });
}
