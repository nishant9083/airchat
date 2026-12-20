import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/features/chat/albums.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 16, 10);
  var n = 0;

  MessageRow msg(
    int seconds, {
    MessageKind kind = MessageKind.image,
    bool outgoing = true,
    String? replyTo,
    DateTime? deletedAt,
    DateTime? at,
    String caption = '',
  }) => MessageRow(
    peerId: 'bob',
    id: 'm${n++}',
    outgoing: outgoing,
    kind: kind,
    body: caption,
    createdAt: at ?? t0.add(Duration(seconds: seconds)),
    delivery: outgoing ? DeliveryStatus.sent : DeliveryStatus.received,
    isRead: true,
    replyToId: replyTo,
    deletedAt: deletedAt,
    callVideo: false,
  );

  /// The list shows newest first; tests write them oldest first.
  List<ChatEntry> group(List<MessageRow> oldestFirst) =>
      groupIntoEntries(oldestFirst.reversed.toList());

  String describe(List<ChatEntry> entries) => entries.reversed
      .map(
        (e) => switch (e) {
          AlbumEntry(:final items) => 'A${items.length}',
          SingleEntry() => 'S',
        },
      )
      .join(' ');

  setUp(() => n = 0);

  test('photos and videos sent together form one album, oldest first', () {
    final ms = [msg(0), msg(1, kind: MessageKind.video), msg(2)];
    final entries = group(ms);
    expect(entries, hasLength(1));
    final album = entries.single as AlbumEntry;
    expect(album.items.map((m) => m.id), ['m0', 'm1', 'm2']);
    expect(album.newest.id, 'm2');
    expect(album.oldest.id, 'm0');
    expect(album.contains('m1'), isTrue);
  });

  test('entries come back newest first, like the list', () {
    final ms = [
      msg(0, kind: MessageKind.text),
      msg(10),
      msg(11),
      msg(20, kind: MessageKind.text),
    ];
    final entries = groupIntoEntries(ms.reversed.toList());
    expect(entries.map((e) => e.newest.id), ['m3', 'm2', 'm0']);
    expect(describe(entries), 'S A2 S');
  });

  test('one photo on its own stays a single message', () {
    expect(describe(group([msg(0)])), 'S');
  });

  test('a text, the other side, or a long gap ends an album', () {
    expect(
      describe(
        group([
          msg(0),
          msg(1),
          msg(2, kind: MessageKind.text),
          msg(3),
          msg(4),
          msg(5, outgoing: false),
          msg(6, outgoing: false),
          // Past the gap: a new album.
          msg(6 + albumGap.inSeconds + 1, outgoing: false),
          msg(8 + albumGap.inSeconds, outgoing: false),
        ]),
      ),
      'A2 S A2 A2 A2',
    );
  });

  test('the gap is between neighbours, so slow transfers still group', () {
    final ms = [for (var i = 0; i < 4; i++) msg(i * (albumGap.inSeconds - 5))];
    expect(describe(group(ms)), 'A4');
  });

  test('replies, deleted photos, stickers, files and voice notes are not '
      'part of albums', () {
    expect(
      describe(
        group([
          msg(0),
          msg(1, replyTo: 'x'),
          msg(2),
          msg(3, deletedAt: t0),
          msg(4, kind: MessageKind.sticker),
          msg(5, kind: MessageKind.file),
          msg(6, kind: MessageKind.audio),
          msg(7),
        ]),
      ),
      'S S S S S S S S',
    );
  });

  test('a photo with a caption stands on its own, like WhatsApp', () {
    expect(
      describe(group([msg(0), msg(1), msg(2, caption: 'Look'), msg(3)])),
      'A2 S S',
    );
  });

  test('a new day starts a new album', () {
    final late = DateTime(2026, 12, 16, 23, 59, 30);
    expect(
      describe(
        group([
          msg(0, at: late),
          msg(0, at: late.add(const Duration(seconds: 10))),
          msg(0, at: late.add(const Duration(seconds: 40))),
          msg(0, at: late.add(const Duration(seconds: 50))),
        ]),
      ),
      'A2 A2',
    );
  });

  test('a long run stays one album, however many', () {
    expect(describe(group([for (var i = 0; i < 12; i++) msg(i)])), 'A12');
    expect(describe(group([for (var i = 0; i < 60; i++) msg(i)])), 'A60');
  });

  test('the grid holds up to four tiles; past that, "+N" hides the rest', () {
    for (var count = minAlbumSize; count <= 30; count++) {
      final rows = albumRows(count);
      final tiles = rows.fold(0, (a, b) => a + b);
      expect(tiles, count < albumGridMax ? count : albumGridMax);
      expect(rows.every((r) => r >= 1 && r <= 2), isTrue, reason: '$count');
    }
    expect(() => albumRows(1), throwsArgumentError);

    AlbumEntry album(int count) =>
        group([for (var i = 0; i < count; i++) msg(i)]).single as AlbumEntry;
    expect(album(3).hiddenCount, 0);
    expect(album(4).hiddenCount, 0);
    expect(album(4).hidden, isEmpty);
    // The fourth tile is covered by "+N", so it is one of the hidden.
    expect(album(5).hiddenCount, 2);
    final big = album(12);
    expect(big.hiddenCount, 9);
    expect(big.hidden.map((m) => m.id).first, big.items[3].id);
    expect(big.hidden.last.id, big.items.last.id);
  });
}
