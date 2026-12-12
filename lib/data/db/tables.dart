import 'package:drift/drift.dart';

/// What a message contains. Stored by name, so values can be added but never
/// renamed.
enum MessageKind { text, image, video, audio, file, call }

/// Where a message is on its way to (or from) the peer. Stored by name.
///
/// Protocol v1 has no acknowledgements, so outgoing messages stop at [sent].
/// [delivered] and [read] are set once transport v2 sends receipts.
enum DeliveryStatus { sending, sent, delivered, read, failed, received }

/// State of a file attached to a message. Stored by name.
enum TransferState { inProgress, completed, failed, canceled }

/// A device we have talked to.
@DataClassName('PeerRow')
class Peers extends Table {
  /// The peer's stable `userId` (see docs/transport/protocol.md).
  TextColumn get id => text()();
  TextColumn get displayName => text()();
  DateTimeColumn get lastSeenAt => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Long-term identity public key, once transport v2 provides one.
  BlobColumn get identityKey => blob().nullable()();

  /// Whether the user has verified [identityKey] (QR / safety number).
  BoolColumn get verified => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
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

  @override
  Set<Column<Object>> get primaryKey => {peerId, id};
}
