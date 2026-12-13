import 'dart:io';
import 'dart:typed_data';

import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/send_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('send_files'));
  tearDown(() => tmp.delete(recursive: true));

  String file(String name, [int size = 10]) {
    final f = File(p.join(tmp.path, name))
      ..writeAsBytesSync(List.filled(size, 1));
    return f.path;
  }

  test('message kind follows the extension', () {
    expect(messageKindForPath('a/photo.JPG'), MessageKind.image);
    expect(messageKindForPath('clip.mp4'), MessageKind.video);
    expect(messageKindForPath('song.mp3'), MessageKind.audio);
    expect(messageKindForPath('report.pdf'), MessageKind.file);
    expect(messageKindForPath('noext'), MessageKind.file);
  });

  test('folders and missing paths are not sendable', () {
    final a = file('a.txt');
    final dir = Directory(p.join(tmp.path, 'folder'))..createSync();
    expect(sendablePaths([a, dir.path, p.join(tmp.path, 'gone.txt')]), [a]);
  });

  test('a pasted image is saved as a dated PNG', () async {
    final path = await savePastedImage(Uint8List.fromList([137, 80, 78, 71]));
    expect(p.basename(path), startsWith('Pasted image '));
    expect(path, endsWith('.png'));
    expect(File(path).readAsBytesSync(), [137, 80, 78, 71]);
    await File(path).parent.delete(recursive: true);
  });

  testWidgets('the confirmation lists the files and their total', (
    tester,
  ) async {
    final paths = [file('one.pdf', 2048), file('two.png', 1024)];
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await confirmSendFiles(
              context,
              name: 'Bob',
              paths: paths,
              skipped: 1,
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Send 2 files to Bob?'), findsOneWidget);
    expect(find.text('one.pdf'), findsOneWidget);
    expect(find.text('Total 3.0 KB · 1 folder skipped'), findsOneWidget);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
  });
}
