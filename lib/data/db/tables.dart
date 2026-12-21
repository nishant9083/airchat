import 'package:drift/drift.dart';

/// What a message contains. Stored by name, so values can be added but never
/// renamed.
///
/// [system] is a notice shown in the conversation (for example a changed
/// security key), never sent to the peer.
enum MessageKind {
  text,
  image,
  video,
  audio,
  file,
  call,
  system,

  /// A sticker from the keyboard (PNG or WebP, often transparent): shown
  /// without a bubble. Added in 2.0; stored by name, so older rows are
  /// unaffected.
  sticker,
}

/// Where a message is on its way to (or from) the peer. Stored by name.
///
/// Outgoing: [queued] (waiting for a connection) → [sending] → [sent] →
/// [delivered] → [read], or [failed]. Protocol v1 peers send no receipts, so
/// their messages stop at [sent]. Incoming messages are [received].
enum DeliveryStatus { sending, sent, delivered, read, failed, received, queued }

/// State of a file attached to a message. Stored by name.
///
/// [paused]: the connection dropped mid-transfer. Protocol v2 transfers
/// continue where they stopped when the peer reconnects.
enum TransferState { inProgress, completed, failed, canceled, paused }

/// A device we have talked to.
@DataClassName('PeerRow')
class Peers extends Table {
  /// The peer's stable `userId` (see docs/transport/protocol.md).
  TextColumn get id => text()();
  TextColumn get displayName => text()();
  DateTimeColumn get lastSeenAt => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// When the chat was pinned to the top of the list; null when it isn't.
  /// Schema 3.
  DateTimeColumn get pinnedAt => dateTime().nullable()();

  /// Connect to this device automatically whenever it can be reached
  /// (schema 5). A device is in the chat list because the user opened it or
  /// it sent a message, so this starts on. See docs/transport/discovery.md.
  BoolColumn get autoConnect => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Addresses a device was reached at (schema 5), so it can be reconnected
/// to when discovery can't see it: on another subnet, or after a restart.
///
/// Not tied to [Peers]: a device can be connected to without being in the
/// chat list. At most five per device are kept (see `PeerAddressRepository`).
@DataClassName('PeerAddressRow')
class PeerAddresses extends Table {
  TextColumn get peerId => text()();
  TextColumn get host => text()();
  IntColumn get port => integer()();

  /// `dialed`: this device connected to it there. `incoming`: it connected
  /// from there (behind NAT that is the router's address).
  TextColumn get source => text()();

  /// When a connection at this address last completed its handshake.
  DateTimeColumn get lastSuccessAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {peerId, host, port};
}

/// The identity key each peer used (trust on first use).
///
/// Kept apart from [Peers] so that connecting to a device does not add it to
/// the chat list.
@DataClassName('PeerIdentityRow')
class PeerIdentities extends Table {
  TextColumn get peerId => text()();

  /// Ed25519 public key accepted for this peer.
  BlobColumn get publicKey => blob()();

  /// The user compared safety numbers and confirmed this key.
  BoolColumn get verified => boolean().withDefault(const Constant(false))();
  DateTimeColumn get firstSeenAt =>
      dateTime().withDefault(currentDateAndTime)();

  /// A different key the peer presented later. Connections are refused until
  /// the user accepts it.
  BlobColumn get pendingKey => blob().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {peerId};
}

/// One chat message, file transfer or call log entry.
///
/// The key is `(peerId, id)`: message ids come from the sender, and v1 ids are
/// timestamps, so two peers may produce the same id.
@DataClassName('MessageRow')
@TableIndex(name: 'messages_by_peer_time', columns: {#peerId, #createdAt})
class Messages extends Table {
  TextColumn get peerId =>
      text().references(Peers, #id, onDelete: KeyAction.cascade)();
  TextColumn get id => text()();
  BoolColumn get outgoing => boolean()();
  TextColumn get kind => textEnum<MessageKind>()();

  /// Message text. For calls: `Incoming` or `Outgoing`.
  TextColumn get body => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get delivery => textEnum<DeliveryStatus>()();

  /// For incoming messages: whether the user has seen it.
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();

  // Attachment (kinds image, video, audio, file).
  TextColumn get fileName => text().nullable()();
  TextColumn get filePath => text().nullable()();
  TextColumn get mimeType => text().nullable()();
  IntColumn get fileSize => integer().nullable()();
  TextColumn get transferState => textEnum<TransferState>().nullable()();
  RealColumn get transferProgress => real().nullable()();

  /// Call length as `mm:ss`, for answered calls.
  TextColumn get callDuration => text().nullable()();

  /// A video call (schema 4). False for voice calls, calls logged before
  /// schema 4 and every other kind of message.
  BoolColumn get callVideo => boolean().withDefault(const Constant(false))();

  // Added in schema 2 (M3 step 4).

  /// The message this one replies to (same conversation). It may since have
  /// been deleted.
  TextColumn get replyToId => text().nullable()();

  /// When the author last edited the text.
  DateTimeColumn get editedAt => dateTime().nullable()();

  /// When the author deleted it for everyone. The row stays, without its
  /// text or file, so the conversation shows where it was.
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// This user's reaction (one emoji), and the peer's.
  TextColumn get myReaction => text().nullable()();
  TextColumn get theirReaction => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {peerId, id};
}

/// Reactions, edits and deletions for a peer that is not connected, sent in
/// order when it is (protocol v2 only). Schema 2.
@DataClassName('PendingActionRow')
class PendingActions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get peerId =>
      text().references(Peers, #id, onDelete: KeyAction.cascade)();

  /// The action as sent: JSON with `type` and its fields.
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
}
