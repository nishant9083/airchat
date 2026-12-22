import 'package:airchat/core/notifications/message_threads.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 22, 10);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));
  const photo = Notice(NoticeKind.photo);
  const video = Notice(NoticeKind.video);

  group('MessageThreads', () {
    test('messages from one chat share one notification', () {
      final threads = MessageThreads();
      final a = threads.add('bob', 'Bob', const Notice.text('hi'), at(0));
      final b = threads.add(
        'bob',
        'Bob',
        const Notice.text('you there?'),
        at(1),
      );

      expect(identical(a.thread, b.thread), isTrue);
      expect(threads.chats, hasLength(1));
      expect(b.thread.count, 2);
      expect(b.thread.lines.map((l) => l.text), ['hi', 'you there?']);
      expect(b.thread.title, 'Bob · 2 messages');
      expect(b.thread.body, 'hi\nyou there?');
    });

    test('one message: just the name and the text', () {
      final t = MessageThreads()
          .add('bob', 'Bob', const Notice.text('hi'), at(0))
          .thread;
      expect(t.title, 'Bob');
      expect(t.body, 'hi');
    });

    test('an album is one line', () {
      final threads = MessageThreads();
      for (var i = 0; i < 4; i++) {
        threads.add('bob', 'Bob', photo, at(i));
      }
      final t = threads.add('bob', 'Bob', video, at(4)).thread;
      expect(t.count, 5);
      expect(t.lines.map((l) => l.text), ['📷 4 photos and 1 video']);
      expect(t.lines.single.time, at(4));
    });

    test('albums of one kind, single items and captions', () {
      final threads = MessageThreads();
      threads.add('a', 'A', video, at(0));
      threads.add('a', 'A', video, at(1));
      expect(threads.chats.single.lines.single.text, '🎥 2 videos');

      // A caption, or text, ends the album line.
      threads.add('a', 'A', const Notice(NoticeKind.photo, 'beach'), at(2));
      threads.add('a', 'A', photo, at(3));
      threads.add('a', 'A', const Notice.text('nice'), at(4));
      threads.add('a', 'A', photo, at(5));
      expect(threads.chats.single.lines.map((l) => l.text), [
        '🎥 2 videos',
        '📷 beach',
        '📷 Photo',
        'nice',
        '📷 Photo',
      ]);
    });

    test('keeps the newest lines but counts every message', () {
      final threads = MessageThreads();
      for (var i = 0; i < MessageThreads.maxLines + 3; i++) {
        threads.add('bob', 'Bob', Notice.text('m$i'), at(i));
      }
      final t = threads.chats.single;
      expect(t.count, MessageThreads.maxLines + 3);
      expect(t.lines, hasLength(MessageThreads.maxLines));
      expect(t.lines.first.text, 'm3');
      expect(t.body.split('\n'), hasLength(MessageThreads.desktopLines));
      expect(t.body.split('\n').last, 'm${MessageThreads.maxLines + 2}');
    });

    test('sounds once per burst', () {
      final threads = MessageThreads();
      bool alert(String peer, int s) =>
          threads.add(peer, peer, const Notice.text('x'), at(s)).alert;
      expect(alert('bob', 0), isTrue);
      expect(alert('bob', 1), isFalse);
      expect(alert('bob', 2), isFalse);
      // Another chat sounds on its own.
      expect(alert('amy', 2), isTrue);
      expect(alert('bob', 3), isTrue);
      expect(alert('bob', 4), isFalse);
    });

    test('chats newest first, with a summary', () {
      final threads = MessageThreads()
        ..add('bob', 'Bob', const Notice.text('1'), at(0))
        ..add('amy', 'Amy', const Notice.text('2'), at(1))
        ..add('bob', 'Bob', const Notice.text('3'), at(2));
      expect(threads.chats.map((c) => c.peerId), ['bob', 'amy']);
      expect(threads.summary, '3 messages from 2 chats');

      threads.remove('bob');
      expect(threads.summary, '1 message from 1 chat');
      threads.clear();
      expect(threads.isEmpty, isTrue);
      // After clearing, a chat starts afresh.
      final t = threads.add('bob', 'Bob', const Notice.text('4'), at(3)).thread;
      expect(t.count, 1);
      expect(t.lines.single.text, '4');
    });

    test('the sender name follows the newest message', () {
      final threads = MessageThreads()
        ..add('bob', 'Bob', const Notice.text('1'), at(0))
        ..add('bob', 'Robert', const Notice.text('2'), at(1));
      expect(threads.chats.single.name, 'Robert');
    });

    test('ids are stable, per chat, and clear of the summary', () {
      expect(MessageThreads.idFor('bob'), MessageThreads.idFor('bob'));
      expect(MessageThreads.idFor('bob'), isNot(MessageThreads.idFor('amy')));
      for (final id in ['', 'a', 'bob', 'x' * 200, 'ключ=']) {
        final n = MessageThreads.idFor(id);
        expect(n, greaterThanOrEqualTo(1000));
        expect(n, lessThanOrEqualTo(0x7FFFFFFF));
      }
    });
  });

  group('fileNotice', () {
    String line(MessageKind kind, {String? fileName, String? caption}) =>
        fileNotice(kind, fileName: fileName, caption: caption).line;

    test('names each kind like the chat list does', () {
      expect(line(MessageKind.image, fileName: 'a.jpg'), '📷 Photo');
      expect(line(MessageKind.image, fileName: 'A.GIF'), '👾 GIF');
      expect(line(MessageKind.video, fileName: 'a.mp4'), '🎥 Video');
      expect(
        line(MessageKind.audio, fileName: 'Voice note 2026-12-22 10.00.00.wav'),
        '🎤 Voice message',
      );
      expect(line(MessageKind.audio, fileName: 'song.mp3'), '🎵 song.mp3');
      expect(line(MessageKind.sticker, fileName: 's.webp'), '💟 Sticker');
      expect(line(MessageKind.file, fileName: 'plan.pdf'), '📄 plan.pdf');
      expect(line(MessageKind.file), '📄 File');
    });

    test('captions show instead of the file name', () {
      expect(
        line(MessageKind.image, fileName: 'a.jpg', caption: 'beach'),
        '📷 beach',
      );
      expect(
        line(MessageKind.file, fileName: 'plan.pdf', caption: 'read this'),
        '📄 read this',
      );
      expect(
        fileNotice(MessageKind.image, fileName: 'a.jpg').isAlbumItem,
        isTrue,
      );
      expect(
        fileNotice(
          MessageKind.image,
          fileName: 'a.jpg',
          caption: 'x',
        ).isAlbumItem,
        isFalse,
      );
    });
  });
}
