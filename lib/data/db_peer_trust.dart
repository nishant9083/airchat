import 'package:airchat/core/logging/log.dart';

import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/identity_repository.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:drift/drift.dart';

/// Trust on first use, stored in the `peer_identities` table.
///
/// - First v2 connection: the key is remembered.
/// - Same key: accepted.
/// - Different key: refused, the key is kept as pending, and a notice is
///   added to the conversation. The user can accept it from the chat menu.
/// - A v1 connection from a peer whose key we know: refused (a downgrade
///   would bypass authentication).
class DbPeerTrust implements PeerTrust {
  DbPeerTrust({
    required IdentityRepository identities,
    required PeerRepository peers,
    required MessageRepository messages,
  }) : _identities = identities,
       _peers = peers,
       _messages = messages;

  final IdentityRepository _identities;
  final PeerRepository _peers;
  final MessageRepository _messages;

  static const String keyChangedNotice =
      'Security key changed. Messages are blocked until you check the '
      'security code and accept the new key (chat menu → Security code).';
  static const String downgradeNotice =
      'This device tried to connect without its security key. The connection '
      'was blocked. If it was reinstalled or downgraded, reset its key from '
      'the chat menu → Security code.';

  @override
  Future<bool> check(
    String peerId, {
    required List<int>? identityKey,
    String? displayName,
  }) async {
    final known = await _identities.find(peerId);
    if (identityKey == null) {
      if (known == null) return true;
      log('Refusing protocol v1 connection from $peerId: key on record');
      await _notice(peerId, displayName, downgradeNotice);
      return false;
    }
    if (known == null) {
      await _identities.remember(peerId, identityKey);
      return true;
    }
    if (_equal(known.publicKey, identityKey)) return true;

    log('Refusing $peerId: identity key changed');
    final alreadyPending =
        known.pendingKey != null && _equal(known.pendingKey!, identityKey);
    if (!alreadyPending) {
      await _identities.setPending(peerId, identityKey);
      await _notice(peerId, displayName, keyChangedNotice);
    }
    return false;
  }

  Future<void> _notice(String peerId, String? name, String text) async {
    await _peers.recordSeen(peerId, displayName: name);
    await _messages.insert(
      MessagesCompanion.insert(
        peerId: peerId,
        id: ChatService.newMessageId(),
        outgoing: false,
        kind: MessageKind.system,
        body: Value(text),
        createdAt: DateTime.now(),
        delivery: DeliveryStatus.received,
        isRead: const Value(false),
      ),
    );
  }

  static bool _equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
