import 'package:airchat/transport/peer_address_book.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('latest success first, no repeats, at most five', () async {
    final book = MemoryPeerAddressBook();
    for (var i = 1; i <= 6; i++) {
      await book.remember(
        'p',
        host: '10.0.0.$i',
        port: 40402,
        source: AddressSource.dialed,
      );
    }
    await book.remember(
      'p',
      host: '10.0.0.3',
      port: 40402,
      source: AddressSource.incoming,
    );
    final hosts = [for (final a in await book.addresses('p')) a.host];
    expect(hosts, ['10.0.0.3', '10.0.0.6', '10.0.0.5', '10.0.0.4', '10.0.0.2']);
    expect((await book.addresses('p')).first.source, AddressSource.incoming);
  });

  test('watchAutoConnect gives the current set, then each change', () async {
    final book = MemoryPeerAddressBook(autoConnect: {'a'});
    final events = <Set<String>>[];
    final sub = book.watchAutoConnect().listen(events.add);
    await Future<void>.delayed(Duration.zero);
    book
      ..setAutoConnect('b', on: true)
      ..setAutoConnect('b', on: true) // no change, no event
      ..setAutoConnect('a', on: false);
    await Future<void>.delayed(Duration.zero);
    expect(events, [
      {'a'},
      {'a', 'b'},
      {'b'},
    ]);
    await sub.cancel();
  });
}
