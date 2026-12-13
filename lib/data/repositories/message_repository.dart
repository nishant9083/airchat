import 'package:airchat/data/db/app_database.dart';
import 'package:drift/drift.dart';

/// One row of the chat list: a peer, their latest message and how many of
/// their messages are unread.
class ChatSummary {
  const ChatSummary({
    required this.peer,
    required this.lastMessage,
    required this.unreadCount,
  });

  final PeerRow peer;
  final MessageRow? lastMessage;
  final int unreadCount;

  /// When this chat was last active, for sorting.
  DateTime get activityAt => lastMessage?.createdAt ?? peer.lastSeenAt;
}

/// A call-log entry with the peer it was with.
typedef CallLogEntry = ({MessageRow call, PeerRow peer});

/// Messages, file transfers and call logs.
///
/// Ordering is by `createdAt`, then insertion order (`rowid`), because
/// timestamps are stored with one-second precision.
class MessageRepository {
  MessageRepository(this._db);

  final AppDatabase _db;

  static const int defaultPageSize = 100;

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Inserts a message. The peer must already exist
  /// (see [PeerRepository.recordSeen]).
  Future<void> insert(
    MessagesCompanion message, {
    InsertMode mode = InsertMode.insert,
  }) => _db.into(_db.messages).insert(message, mode: mode);

  Future<void> setDelivery(String peerId, String id, DeliveryStatus status) =>
      (_db.update(_db.messages)
            ..where((m) => m.peerId.equals(peerId) & m.id.equals(id)))
          .write(MessagesCompanion(delivery: Value(status)));

  /// Updates the transfer of the in-progress or paused file message with
  /// [id] and returns the rows that were changed (as they were before the
  /// update).
  ///
  /// Transfer events carry only the message id, so this matches on id among
  /// messages that are still transferring. A pause keeps the last progress;
  /// [filePath] replaces the stored path (the receiver may rename the file
  /// when it finishes).
  Future<List<MessageRow>> updateTransfer(
    String id, {
    required TransferState state,
    double? progress,
    String? filePath,
  }) {
    final outgoingFailed = state == TransferState.failed;
    return _db.transaction(() async {
      Expression<bool> match($MessagesTable m) =>
          m.id.equals(id) &
          m.transferState.isInValues(const [
            TransferState.inProgress,
            TransferState.paused,
          ]);
      final rows = await (_db.select(_db.messages)..where(match)).get();
      if (rows.isEmpty) return rows;
      await (_db.update(_db.messages)..where(match)).write(
        MessagesCompanion(
          transferState: Value(state),
          transferProgress: state == TransferState.paused && progress == null
              ? const Value.absent()
              : Value(progress),
          filePath: filePath == null ? const Value.absent() : Value(filePath),
          // A failed upload means the message itself wasn't delivered.
          delivery: outgoingFailed
              ? const Value(DeliveryStatus.failed)
              : const Value.absent(),
        ),
      );
      return rows;
    });
  }

  /// Repairs state left by a previous run that ended mid-send. Call once at
  /// startup.
  ///
  /// - Outgoing transfers that were running or paused go back in the outbox
  ///   as paused; v2 peers continue them where they stopped.
  /// - Incoming transfers that were running are paused; they continue when
  ///   the sender offers the file again.
  /// - Text messages stuck in "sending" go back in the outbox.
  Future<void> recoverAfterRestart() => _db.transaction(() async {
    await (_db.update(_db.messages)..where(
          (m) =>
              m.transferState.isInValues(const [
                TransferState.inProgress,
                TransferState.paused,
              ]) &
              m.outgoing.equals(true),
        ))
        .write(
          const MessagesCompanion(
            transferState: Value(TransferState.paused),
            delivery: Value(DeliveryStatus.queued),
          ),
        );
    await (_db.update(_db.messages)
          ..where((m) => m.transferState.equalsValue(TransferState.inProgress)))
        .write(
          const MessagesCompanion(transferState: Value(TransferState.paused)),
        );
    await (_db.update(_db.messages)..where(
          (m) =>
              m.outgoing.equals(true) &
              m.kind.equalsValue(MessageKind.text) &
              m.delivery.equalsValue(DeliveryStatus.sending),
        ))
        .write(const MessagesCompanion(delivery: Value(DeliveryStatus.queued)));
  });

  /// Marks the peer's incoming messages read and returns the ids that were
  /// unread (for read receipts).
  Future<List<String>> markConversationRead(String peerId) =>
      _db.transaction(() async {
        Expression<bool> unread($MessagesTable m) =>
            m.peerId.equals(peerId) &
            m.outgoing.equals(false) &
            m.isRead.equals(false);
        final rows = await (_db.select(_db.messages)..where(unread)).get();
        await (_db.update(
          _db.messages,
        )..where(unread)).write(const MessagesCompanion(isRead: Value(true)));
        return [
          for (final r in rows)
            if (r.kind != MessageKind.system) r.id,
        ];
      });

  /// Applies a delivery or read receipt to our outgoing messages. Status only
  /// moves forward (`sent → delivered → read`), so late or repeated receipts
  /// are harmless.
  Future<void> applyReceipt(
    String peerId,
    Iterable<String> ids,
    DeliveryStatus status,
  ) {
    final before = switch (status) {
      DeliveryStatus.delivered => const [
        DeliveryStatus.queued,
        DeliveryStatus.sending,
        DeliveryStatus.sent,
        DeliveryStatus.failed,
      ],
      DeliveryStatus.read => const [
        DeliveryStatus.queued,
        DeliveryStatus.sending,
        DeliveryStatus.sent,
        DeliveryStatus.delivered,
        DeliveryStatus.failed,
      ],
      _ => const <DeliveryStatus>[],
    };
    if (before.isEmpty) return Future.value();
    return (_db.update(_db.messages)..where(
          (m) =>
              m.peerId.equals(peerId) &
              m.outgoing.equals(true) &
              m.id.isIn(ids.toList()) &
              m.delivery.isIn(before.map((d) => d.name)),
        ))
        .write(MessagesCompanion(delivery: Value(status)));
  }

  /// Outgoing messages waiting to be sent to [peerId], oldest first.
  Future<List<MessageRow>> outbox(String peerId) {
    final query = _db.select(_db.messages)
      ..where(
        (m) =>
            m.peerId.equals(peerId) &
            m.outgoing.equals(true) &
            m.delivery.equalsValue(DeliveryStatus.queued),
      )
      ..orderBy([
        (m) => OrderingTerm.asc(m.createdAt),
        (_) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
      ]);
    return query.get();
  }

  /// Puts text messages that were sent to [peerId] but never acknowledged
  /// back in the outbox. Only for peers that send receipts (they drop
  /// duplicates), so nothing is shown twice.
  Future<void> requeueUnacked(String peerId) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.outgoing.equals(true) &
                m.kind.equalsValue(MessageKind.text) &
                m.delivery.equalsValue(DeliveryStatus.sent),
          ))
          .write(
            const MessagesCompanion(delivery: Value(DeliveryStatus.queued)),
          );

  /// Sets the delivery status only if it is currently one of [from], so a
  /// receipt that arrived first is never overwritten.
  Future<void> setDeliveryIf(
    String peerId,
    String id,
    DeliveryStatus status, {
    required List<DeliveryStatus> from,
  }) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.delivery.isIn(from.map((d) => d.name)),
          ))
          .write(MessagesCompanion(delivery: Value(status)));

  /// Marks a queued attachment as being sent.
  /// Marks a file message as sending. A resumed transfer keeps its progress.
  Future<void> startTransfer(String peerId, String id) =>
      (_db.update(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId) & m.id.equals(id))).write(
        MessagesCompanion.custom(
          delivery: Constant(DeliveryStatus.sending.name),
          transferState: Constant(TransferState.inProgress.name),
          transferProgress: coalesce([
            _db.messages.transferProgress,
            const Constant(0.0),
          ]),
        ),
      );

  /// Puts a failed outgoing message back in the outbox.
  Future<void> requeue(String peerId, String id) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.outgoing.equals(true),
          ))
          .write(
            const MessagesCompanion(
              delivery: Value(DeliveryStatus.queued),
              transferState: Value(null),
              transferProgress: Value(null),
            ),
          );

  /// Peers with at least one queued outgoing message.
  Future<List<String>> peersWithQueued() async {
    final query = _db.selectOnly(_db.messages, distinct: true)
      ..addColumns([_db.messages.peerId])
      ..where(
        _db.messages.outgoing.equals(true) &
            _db.messages.delivery.equalsValue(DeliveryStatus.queued),
      );
    return [
      for (final row in await query.get()) row.read(_db.messages.peerId)!,
    ];
  }

  /// Deletes messages and returns them, so callers can delete their files.
  Future<List<MessageRow>> delete(String peerId, Iterable<String> ids) {
    final idList = ids.toList();
    return _db.transaction(() async {
      final query = _db.select(_db.messages)
        ..where((m) => m.peerId.equals(peerId) & m.id.isIn(idList));
      final rows = await query.get();
      await (_db.delete(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId) & m.id.isIn(idList))).go();
      return rows;
    });
  }

  /// Deletes a whole conversation (the peer stays) and returns the messages.
  Future<List<MessageRow>> clearConversation(String peerId) {
    return _db.transaction(() async {
      final rows = await (_db.select(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId))).get();
      await (_db.delete(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId))).go();
      return rows;
    });
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// The newest [limit] messages with [peerId], **newest first**.
  Stream<List<MessageRow>> watchConversation(
    String peerId, {
    int limit = defaultPageSize,
  }) {
    final query = _db.select(_db.messages)
      ..where((m) => m.peerId.equals(peerId))
      ..orderBy([
        (m) => OrderingTerm.desc(m.createdAt),
        (_) => OrderingTerm.desc(const CustomExpression<int>('rowid')),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// Messages of the given [kinds] with [peerId], newest first. Used for the
  /// shared-media panel.
  Stream<List<MessageRow>> watchKinds(String peerId, Set<MessageKind> kinds) {
    final query = _db.select(_db.messages)
      ..where(
        (m) =>
            m.peerId.equals(peerId) &
            m.kind.isIn(kinds.map((k) => k.name)) &
            m.filePath.isNotNull(),
      )
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]);
    return query.watch();
  }

  Future<MessageRow?> find(String peerId, String id) => (_db.select(
    _db.messages,
  )..where((m) => m.peerId.equals(peerId) & m.id.equals(id))).getSingleOrNull();

  /// Every peer with their latest message and unread count, most recently
  /// active first.
  Stream<List<ChatSummary>> watchChatList() {
    return _db
        .customSelect(
          '''
SELECT p.id AS p_id, p.display_name AS p_display_name,
       p.last_seen_at AS p_last_seen_at, p.created_at AS p_created_at,
       (SELECT COUNT(*) FROM messages u
         WHERE u.peer_id = p.id AND u.outgoing = 0 AND u.is_read = 0) AS unread,
       m.*
FROM peers p
LEFT JOIN messages m ON m.rowid = (
  SELECT m2.rowid FROM messages m2 WHERE m2.peer_id = p.id
  ORDER BY m2.created_at DESC, m2.rowid DESC LIMIT 1)
ORDER BY COALESCE(m.created_at, p.last_seen_at) DESC
''',
          readsFrom: {_db.peers, _db.messages},
        )
        .watch()
        .map((rows) => rows.map(_summaryFromRow).toList());
  }

  ChatSummary _summaryFromRow(QueryRow row) {
    final data = row.data;
    final peer = _db.peers.map({
      'id': data['p_id'],
      'display_name': data['p_display_name'],
      'last_seen_at': data['p_last_seen_at'],
      'created_at': data['p_created_at'],
    });
    final last = data['id'] == null ? null : _db.messages.map(data);
    return ChatSummary(
      peer: peer,
      lastMessage: last,
      unreadCount: data['unread'] as int,
    );
  }

  /// All call-log entries, newest first.
  Stream<List<CallLogEntry>> watchCallLog() {
    final query =
        _db.select(_db.messages).join([
            innerJoin(_db.peers, _db.peers.id.equalsExp(_db.messages.peerId)),
          ])
          ..where(_db.messages.kind.equalsValue(MessageKind.call))
          ..orderBy([OrderingTerm.desc(_db.messages.createdAt)]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          (call: r.readTable(_db.messages), peer: r.readTable(_db.peers)),
      ],
    );
  }

  /// Total unread incoming messages across all chats.
  Stream<int> watchUnreadTotal() {
    final count = _db.messages.id.count();
    final query = _db.selectOnly(_db.messages)
      ..addColumns([count])
      ..where(
        _db.messages.outgoing.equals(false) & _db.messages.isRead.equals(false),
      );
    return query.map((r) => r.read(count) ?? 0).watchSingle();
  }
}
