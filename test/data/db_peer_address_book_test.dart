import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/db_peer_address_book.dart';
import 'package:airchat/data/repositories/peer_address_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/transport/peer_address_book.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  late PeerRepository peers;
  late PeerAddressRepository addresses;
  late DbPeerAddressBook book;

  setUp(() {
    db = openTestDatabase();
    peers = PeerRepository(db);
    addresses = PeerAddressRepository(db);
    book = DbPeerAddressBook(peers: peers, addresses: addresses);
  });

  tearDown(() => db.close());

  test(
    'addresses: latest success first, updated in place, at most five',
    () async {
      final start = DateTime(2026, 12, 20);
      for (var i = 1; i <= 6; i++) {
        await addresses.remember(
          'p',
          host: '10.0.0.$i',
          port: 40402,
          source: 'dialed',
          at: start.add(Duration(minutes: i)),
        );
      }
      // Reached again at an old address: it moves to the front.
      await addresses.remember(
        'p',
        host: '10.0.0.2',
        port: 40402,
        source: 'incoming',
        at: start.add(const Duration(hours: 1)),
      );
      final list = await book.addresses('p');
      expect(
        [for (final a in list) a.host],
        ['10.0.0.2', '10.0.0.6', '10.0.0.5', '10.0.0.4', '10.0.0.3'],
      );
      expect(list.first.source, AddressSource.incoming);
      expect(await book.addresses('other'), isEmpty);
    },
  );

  test('remember through the book stores the source by name', () async {
    await book.remember(
      'p',
      host: '192.168.1.30',
      port: 40402,
      source: AddressSource.dialed,
    );
    expect((await addresses.forPeer('p')).single.source, 'dialed');
  });

  test('auto-connect follows the chat list: new chats on, turned off, '
      'deleted', () async {
    final events = <Set<String>>[];
    final sub = book.watchAutoConnect().listen(events.add);
    addTearDown(sub.cancel);
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 50));

    await settle();
    await peers.recordSeen('bob', displayName: 'Bob');
    await settle();
    await peers.recordSeen('carol', displayName: 'Carol');
    await settle();
    await peers.recordSeen('bob'); // seen again: no change, no event
    await settle();
    await peers.setAutoConnect('bob', on: false);
    await settle();
    await peers.delete('carol');
    await settle();

    expect(events, [
      <String>{},
      {'bob'},
      {'bob', 'carol'},
      {'carol'},
      <String>{},
    ]);
  });
}
