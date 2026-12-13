import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/db_peer_trust.dart';
import 'package:airchat/data/repositories/identity_repository.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/features/qr/contact_code.dart';
import 'package:airchat/features/qr/use_contact_code.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../data/test_db.dart';

void main() {
  late AppDatabase db;
  late IdentityRepository identities;
  late List<String> attempts;
  late List<String> added;
  late Map<String, String> answers;
  late Set<String> connected;
  late ContactCodeHandler handler;

  final key = List<int>.filled(32, 1);
  final otherKey = List<int>.filled(32, 2);
  ContactCode codeFor(List<int> k, {List<String>? hosts}) => ContactCode(
    userId: 'bob',
    name: 'Bob',
    hosts: hosts ?? const ['10.0.0.1', '192.168.1.5'],
    port: 40402,
    publicKey: k,
  );

  setUp(() {
    db = openTestDatabase();
    identities = IdentityRepository(db);
    attempts = [];
    added = [];
    answers = {'192.168.1.5': 'bob'};
    connected = {};
    handler = ContactCodeHandler(
      ownUserId: 'me',
      identities: identities,
      ensurePeer: (id, name) async => added.add('$id:$name'),
      isConnected: connected.contains,
      connect: (host, port) async {
        attempts.add(host);
        final id = answers[host];
        if (id == null) throw Exception('no answer');
        return id;
      },
    );
  });

  tearDown(() => db.close());

  test('a new contact: key pinned and verified, then connected', () async {
    final result = await handler.use(codeFor(key));
    expect(result.trust, CodeTrust.verified);
    expect(result.connected, isTrue);
    final row = (await identities.find('bob'))!;
    expect(row.publicKey, key);
    expect(row.verified, isTrue);
    expect(added, ['bob:Bob']);
    expect(attempts, ['10.0.0.1', '192.168.1.5'], reason: 'tries in order');
  });

  test('the same key as on record becomes verified', () async {
    await identities.remember('bob', key);
    final result = await handler.use(codeFor(key));
    expect(result.trust, CodeTrust.verified);
    expect((await identities.find('bob'))!.verified, isTrue);
  });

  test('a pending changed key that matches the code is accepted', () async {
    await identities.remember('bob', key);
    await identities.setPending('bob', otherKey);
    final result = await handler.use(codeFor(otherKey));
    expect(result.trust, CodeTrust.changeAccepted);
    final row = (await identities.find('bob'))!;
    expect(row.publicKey, otherKey);
    expect(row.pendingKey, isNull);
    expect(row.verified, isTrue);
  });

  test('a different key changes nothing and does not connect', () async {
    await identities.remember('bob', key);
    final result = await handler.use(codeFor(otherKey));
    expect(result.trust, CodeTrust.mismatch);
    final row = (await identities.find('bob'))!;
    expect(row.publicKey, key);
    expect(row.verified, isFalse);
    expect(attempts, isEmpty);
    expect(added, isEmpty);
  });

  test('a different key that is not the pending one is a mismatch', () async {
    await identities.remember('bob', key);
    await identities.setPending('bob', List<int>.filled(32, 3));
    expect((await handler.use(codeFor(otherKey))).trust, CodeTrust.mismatch);
  });

  test('our own code is recognised', () async {
    final own = ContactCode(
      userId: 'me',
      name: 'Me',
      hosts: const [],
      port: 1,
      publicKey: key,
    );
    expect((await handler.use(own)).trust, CodeTrust.ownCode);
    expect(await identities.find('me'), isNull);
  });

  test('another device answering at the address is not counted', () async {
    answers = {'10.0.0.1': 'mallory'};
    final result = await handler.use(codeFor(key));
    expect(result.trust, CodeTrust.verified);
    expect(result.connected, isFalse);
  });

  test('an already connected contact is not dialled again', () async {
    connected.add('bob');
    final result = await handler.use(codeFor(key));
    expect(result.connected, isTrue);
    expect(attempts, isEmpty);
  });

  test('after scanning, an impostor with another key is refused', () async {
    await handler.use(codeFor(key, hosts: const []));
    final trust = DbPeerTrust(
      identities: identities,
      peers: PeerRepository(db),
      messages: MessageRepository(db),
    );
    expect(await trust.check('bob', identityKey: otherKey), isFalse);
    expect(await trust.check('bob', identityKey: key), isTrue);
  });
}
