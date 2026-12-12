import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/db_peer_trust.dart';
import 'package:airchat/data/repositories/identity_repository.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  late IdentityRepository identities;
  late MessageRepository messages;
  late DbPeerTrust trust;
  final keyA = List<int>.filled(32, 1);
  final keyB = List<int>.filled(32, 2);

  setUp(() {
    db = openTestDatabase();
    identities = IdentityRepository(db);
    messages = MessageRepository(db);
    trust = DbPeerTrust(
      identities: identities,
      peers: PeerRepository(db),
      messages: messages,
    );
  });

  tearDown(() => db.close());

  Future<List<String?>> notices() async => [
    for (final m in await messages.watchConversation('bob').first)
      if (m.kind == MessageKind.system) m.body,
  ];

  test('first key is trusted and remembered; same key accepted', () async {
    expect(await trust.check('bob', identityKey: keyA), isTrue);
    expect((await identities.find('bob'))!.publicKey, keyA);
    expect(await trust.check('bob', identityKey: keyA), isTrue);
    expect(await notices(), isEmpty);
  });

  test(
    'a changed key is refused once, noted once, and can be accepted',
    () async {
      await trust.check('bob', identityKey: keyA);
      await identities.setVerified('bob', verified: true);

      expect(await trust.check('bob', identityKey: keyB), isFalse);
      expect(await trust.check('bob', identityKey: keyB), isFalse);
      expect(await notices(), [DbPeerTrust.keyChangedNotice]);
      expect((await identities.find('bob'))!.pendingKey, keyB);

      await identities.acceptPending('bob');
      final row = (await identities.find('bob'))!;
      expect(row.publicKey, keyB);
      expect(row.pendingKey, isNull);
      expect(row.verified, isFalse);
      expect(await trust.check('bob', identityKey: keyB), isTrue);
    },
  );

  test('v1 is allowed for unknown peers and refused for known ones', () async {
    expect(await trust.check('bob', identityKey: null), isTrue);
    await trust.check('bob', identityKey: keyA);
    expect(await trust.check('bob', identityKey: null), isFalse);
    expect(await notices(), [DbPeerTrust.downgradeNotice]);

    await identities.forget('bob');
    expect(await trust.check('bob', identityKey: null), isTrue);
  });
}
