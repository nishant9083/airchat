import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/repositories/identity_repository.dart';
import 'package:airchat/data/repositories/message_repository.dart';
import 'package:airchat/data/repositories/peer_address_repository.dart';
import 'package:airchat/data/repositories/peer_repository.dart';
import 'package:airchat/data/transfer_meter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The open database. Overridden at startup (see `app/bootstrap.dart`) and
/// in tests with an in-memory one.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider is not overridden'),
);

/// This install's identity key. Overridden at startup.
final deviceIdentityProvider = Provider<DeviceIdentity>(
  (ref) => throw UnimplementedError('deviceIdentityProvider is not overridden'),
);

final identityRepositoryProvider = Provider<IdentityRepository>(
  (ref) => IdentityRepository(ref.watch(appDatabaseProvider)),
);

/// The key a peer uses and whether it was verified; null if never connected
/// over protocol v2.
final peerIdentityProvider = StreamProvider.family<PeerIdentityRow?, String>(
  (ref, peerId) => ref.watch(identityRepositoryProvider).watch(peerId),
);

final peerRepositoryProvider = Provider<PeerRepository>(
  (ref) => PeerRepository(ref.watch(appDatabaseProvider)),
);

final messageRepositoryProvider = Provider<MessageRepository>(
  (ref) => MessageRepository(ref.watch(appDatabaseProvider)),
);

/// The chat write path. Overridden at startup, because it needs the
/// transport and UI hooks.
final chatServiceProvider = Provider<ChatService>(
  (ref) => throw UnimplementedError('chatServiceProvider is not overridden'),
);

/// Every conversation, most recently active first.
final chatListProvider = StreamProvider<List<ChatSummary>>(
  (ref) => ref.watch(messageRepositoryProvider).watchChatList(),
);

/// One message, by conversation and id.
typedef MessageRef = ({String peerId, String id});

/// A single message, kept up to date (for reply quotes).
final messageProvider = StreamProvider.family<MessageRow?, MessageRef>(
  (ref, m) => ref.watch(messageRepositoryProvider).watchOne(m.peerId, m.id),
);

/// Which part of a conversation to load.
typedef ConversationQuery = ({String peerId, int limit});

/// The newest `limit` messages with a peer, newest first.
final conversationProvider =
    StreamProvider.family<List<MessageRow>, ConversationQuery>(
      (ref, q) => ref
          .watch(messageRepositoryProvider)
          .watchConversation(q.peerId, limit: q.limit),
    );

/// A peer's images, videos and files, newest first.
final sharedMediaProvider = StreamProvider.family<List<MessageRow>, String>(
  (ref, peerId) => ref.watch(messageRepositoryProvider).watchKinds(peerId, {
    MessageKind.image,
    MessageKind.video,
    MessageKind.file,
    MessageKind.audio,
  }),
);

/// Files shared in any chat, newest first (the attach sheet's Recent).
final sharedFilesProvider = StreamProvider.autoDispose<List<SharedFileEntry>>(
  (ref) => ref.watch(messageRepositoryProvider).watchSharedFiles(),
);

/// Speed and time left of a running transfer, by message id; null until
/// there is enough data or once it ends.
final transferRateProvider = StreamProvider.autoDispose
    .family<TransferRate?, String>((ref, id) {
      final meter = ref.watch(chatServiceProvider).meter;
      return meter.changes
          .where((changed) => changed == id)
          .map((_) => meter.rateOf(id));
    });

/// One stored peer, or null if we have never talked to them.
final peerAddressRepositoryProvider = Provider<PeerAddressRepository>(
  (ref) => PeerAddressRepository(ref.watch(appDatabaseProvider)),
);

/// Addresses a device was reached at, most recent first (contact info).
final peerAddressesProvider =
    StreamProvider.family<List<PeerAddressRow>, String>(
      (ref, peerId) =>
          ref.watch(peerAddressRepositoryProvider).watchForPeer(peerId),
    );

final peerProvider = StreamProvider.family<PeerRow?, String>(
  (ref, id) => ref.watch(peerRepositoryProvider).watch(id),
);

/// Call history, newest first.
final callLogProvider = StreamProvider<List<CallLogEntry>>(
  (ref) => ref.watch(messageRepositoryProvider).watchCallLog(),
);

/// Unread incoming messages across all chats.
final unreadTotalProvider = StreamProvider<int>(
  (ref) => ref.watch(messageRepositoryProvider).watchUnreadTotal(),
);
